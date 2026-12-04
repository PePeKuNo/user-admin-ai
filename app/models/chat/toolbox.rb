# Tools the AI assistant calls. Every number and every list in an answer comes from
# here (computed by PostgreSQL), never from the model's own counting.
# Each tool returns [result_hash, ui_action_or_nil].
class Chat::Toolbox
  LIST_COLUMNS = %w[ last_seen_at name email_address job_position status ].freeze
  GROUPS = {
    "status" => "users.status",
    "job_position" => "COALESCE(users.job_position, '(none)')",
    "email_domain" => "split_part(users.email_address, '@', 2)",
    "last_seen_month" => "COALESCE(to_char(users.last_seen_at AT TIME ZONE 'UTC', 'YYYY-MM'), '(never)')",
    "last_seen_year" => "COALESCE(to_char(users.last_seen_at AT TIME ZONE 'UTC', 'YYYY'), '(never)')"
  }.freeze

  filter = UserFilter::JSON_SCHEMA

  DEFINITIONS = [
    {
      name: "count_users",
      description: "Exact number of users matching a filter, with the active/blocked split and the earliest/latest last-seen time. Use it for every 'how many' question.",
      parameters: { type: "object", properties: { filter: filter }, required: [ "filter" ] }
    },
    {
      name: "list_users",
      description: "Users matching a filter, sorted, paginated (max 50 per call). The result also has the exact total. Use it to name users, find the newest/oldest, look up a person, etc.",
      parameters: {
        type: "object",
        properties: {
          filter: filter,
          sort_by: { type: "string", enum: LIST_COLUMNS },
          sort_direction: { type: "string", enum: %w[ asc desc ] },
          limit: { type: "integer", minimum: 1, maximum: 50 },
          offset: { type: "integer", minimum: 0 }
        },
        required: [ "filter" ]
      }
    },
    {
      name: "group_users",
      description: "Count users per group (status, job position, e-mail domain, last-seen month or year), largest groups first. Use it for 'most common', 'per', 'breakdown' questions.",
      parameters: {
        type: "object",
        properties: {
          filter: filter,
          group_by: { type: "string", enum: GROUPS.keys },
          limit: { type: "integer", minimum: 1, maximum: 200, description: "Max groups to return (default 50)" }
        },
        required: [ "filter", "group_by" ]
      }
    },
    {
      name: "select_users_in_table",
      description: "Tick the checkboxes of matching users in the user table on screen (does NOT block or delete anyone). mode: replace = select exactly these, add/remove = change the current selection, clear = untick everything (filter ignored). If a table filter is active, only rows visible in it are selected.",
      parameters: {
        type: "object",
        properties: { filter: filter, mode: { type: "string", enum: %w[ replace add remove clear ] } },
        required: [ "filter", "mode" ]
      }
    },
    {
      name: "filter_table",
      description: "Show only matching users in the user table on screen (hides the others). Set show_all to true to remove the table filter and show everyone.",
      parameters: {
        type: "object",
        properties: {
          filter: filter,
          label: { type: "string", description: "Short human description shown above the table, e.g. 'blocked users from thiel.test'" },
          show_all: { type: "boolean", description: "true = remove the table filter (filter is then ignored)" }
        },
        required: [ "filter", "label" ]
      }
    }
  ].freeze

  def initialize(chat)
    @chat = chat
    @user = chat.user
  end

  def call(name, input)
    input = input.to_h.deep_stringify_keys
    case name
    when "count_users" then [ count_users(input), nil ]
    when "list_users" then [ list_users(input), nil ]
    when "group_users" then [ group_users(input), nil ]
    when "select_users_in_table" then select_users(input)
    when "filter_table" then filter_table(input)
    else raise UserFilter::Invalid, "Unknown tool #{name}"
    end
  end

  private
    def filter_for(input) = UserFilter.new(input["filter"], current_user: @user)

    def count_users(input)
      filter_for(input).run do |scope|
        by_status = scope.group(:status).count
        { count: by_status.values.sum, active: by_status.fetch("active", 0), blocked: by_status.fetch("blocked", 0),
          earliest_last_seen: scope.minimum(:last_seen_at)&.iso8601, latest_last_seen: scope.maximum(:last_seen_at)&.iso8601 }
      end
    end

    def list_users(input)
      column = LIST_COLUMNS.include?(input["sort_by"]) ? input["sort_by"] : "last_seen_at"
      direction = input["sort_direction"] == "asc" ? :asc : :desc
      limit = input.fetch("limit", 20).to_i.clamp(1, 50)
      offset = [ input.fetch("offset", 0).to_i, 0 ].max

      filter_for(input).run do |scope|
        order = User.arel_table[column].public_send(direction).public_send(direction == :asc ? :nulls_first : :nulls_last)
        users = scope.order(order, :id).limit(limit).offset(offset).to_a
        { total: scope.count, offset: offset, returned: users.size, users: users.map { |u| serialize(u) } }
      end
    end

    def group_users(input)
      expression = GROUPS.fetch(input["group_by"]) { raise UserFilter::Invalid, "group_by must be one of #{GROUPS.keys.join(", ")}" }
      limit = input.fetch("limit", 50).to_i.clamp(1, 200)

      filter_for(input).run do |scope|
        counts = scope.group(Arel.sql(expression)).count.sort_by { |value, count| [ -count, value.to_s ] }
        { total_users: counts.sum(&:last), total_groups: counts.size,
          groups: counts.first(limit).map { |value, count| { value: value, count: count } } }
      end
    end

    def select_users(input)
      mode = %w[ replace add remove clear ].include?(input["mode"]) ? input["mode"] : "replace"
      return [ { selected: 0, mode: "clear" }, { type: "select", mode: "clear", ids: [] } ] if mode == "clear"

      filter_for(input).run do |scope|
        scope = @chat.table_scope.merge(scope)
        users = scope.order(:id).pluck(:id, :name)
        result = { matched: users.size, mode: mode, sample: users.first(10).map(&:last) }
        result[:note] = "Only rows visible under the active table filter were considered." if @chat.table_filter
        [ result, { type: "select", mode: mode, ids: users.map(&:first) } ]
      end
    end

    def filter_table(input)
      if input["show_all"] || input["filter"].nil?
        @chat.table_filter = nil
        return [ { table_filter: "removed", visible: User.count }, { type: "filter" } ]
      end

      filter = filter_for(input)
      visible = filter.run(&:count)
      @chat.table_filter = { "conditions" => filter.conditions, "label" => input["label"].to_s.truncate(120) }
      [ { visible: visible, label: input["label"] }, { type: "filter" } ]
    end

    def serialize(user)
      { id: user.id, name: user.name, email: user.email_address, job_position: user.job_position,
        status: user.status, last_seen_at: user.last_seen_at&.iso8601, is_current_user: user.id == @user.id }
    end
end
