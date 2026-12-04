# Structured filter over users, used by the AI assistant tools and the users table.
# The model never writes SQL: it passes this JSON object and every value is bound
# as a query parameter. Regexes are PostgreSQL case-insensitive regexes (~*).
class UserFilter
  class Invalid < StandardError; end

  REGEX_FIELDS = {
    "name_regex" => [ :name, "~*" ],
    "email_regex" => [ :email_address, "~*" ],
    "job_position_regex" => [ :job_position, "~*" ],
    "not_name_regex" => [ :name, "!~*" ],
    "not_email_regex" => [ :email_address, "!~*" ],
    "not_job_position_regex" => [ :job_position, "!~*" ]
  }.freeze
  KEYS = (REGEX_FIELDS.keys + %w[ status ids exclude_current_user last_seen_from last_seen_to ]).freeze

  JSON_SCHEMA = {
    type: "object",
    description: "All conditions are combined with AND. Omit a key to not filter on it. Empty object = all users.",
    properties: {
      status: { type: "string", enum: %w[ active blocked ] },
      name_regex: { type: "string", description: "PostgreSQL case-insensitive regex on full name, e.g. '^m' or '\\m(dr|mr)\\.'" },
      email_regex: { type: "string", description: "Regex on e-mail, e.g. '^[sp]' (starts with s or p) or '@thiel\\.test$' (domain)" },
      job_position_regex: { type: "string", description: "Regex on job position" },
      not_name_regex: { type: "string", description: "Exclude users whose name matches" },
      not_email_regex: { type: "string", description: "Exclude users whose e-mail matches" },
      not_job_position_regex: { type: "string", description: "Exclude users whose job position matches" },
      ids: { type: "array", items: { type: "integer" }, description: "Only these user ids" },
      exclude_current_user: { type: "boolean", description: "true = leave out the signed-in user" },
      last_seen_from: { type: "string", description: "ISO 8601 date/time, inclusive lower bound of last seen time (UTC)" },
      last_seen_to: { type: "string", description: "ISO 8601 date/time, exclusive upper bound of last seen time (UTC)" }
    }
  }.freeze

  attr_reader :conditions

  def initialize(conditions, current_user: nil)
    @conditions = (conditions || {}).to_h.deep_stringify_keys.compact
    @current_user = current_user
    validate!
  end

  def apply(scope = User.all)
    scope = scope.where(status: conditions["status"]) if conditions["status"]
    scope = scope.where(id: conditions["ids"]) if conditions["ids"]
    scope = scope.where.not(id: @current_user.id) if conditions["exclude_current_user"] && @current_user
    scope = scope.where(last_seen_at: last_seen_from..) if conditions["last_seen_from"]
    scope = scope.where(last_seen_at: ...last_seen_to) if conditions["last_seen_to"]

    REGEX_FIELDS.each do |key, (column, operator)|
      next unless conditions[key]

      # NULL job positions never match a regex, so "not matching" should keep them.
      sql = "COALESCE(users.#{column}, '') #{operator} ?"
      scope = scope.where(sql, self.class.postgres_regex(conditions[key]))
    end
    scope
  end

  # Models write \b for a word boundary (Perl/JS); in PostgreSQL \b is a backspace, \y is the boundary.
  def self.postgres_regex(pattern)
    pattern.gsub(/(?<!\\)\\b/, "\\\\y")
  end

  # Runs the query; turns PostgreSQL regex errors into a readable message for the model.
  def run
    yield apply
  rescue ActiveRecord::StatementInvalid => e
    raise Invalid, "Query failed (check the regex syntax): #{e.cause&.message&.lines&.first&.strip || e.message}"
  end

  private
    def validate!
      unknown = conditions.keys - KEYS
      raise Invalid, "Unknown filter keys: #{unknown.join(", ")}. Allowed: #{KEYS.join(", ")}" if unknown.any?
      raise Invalid, "status must be active or blocked" if conditions["status"] && !User.statuses.key?(conditions["status"])
      raise Invalid, "ids must be an array of integers" if conditions["ids"] && !(conditions["ids"].is_a?(Array) && conditions["ids"].all?(Integer))

      REGEX_FIELDS.each_key do |key|
        raise Invalid, "#{key} must be a non-empty string" if conditions.key?(key) && !(conditions[key].is_a?(String) && conditions[key].present?)
      end
      last_seen_from
      last_seen_to
    end

    def last_seen_from = parse_time("last_seen_from")
    def last_seen_to = parse_time("last_seen_to")

    def parse_time(key)
      return unless conditions[key]

      ActiveSupport::TimeZone["UTC"].iso8601(conditions[key])
    rescue ArgumentError
      raise Invalid, "#{key} must be an ISO 8601 date or time, got #{conditions[key].inspect}"
    end
end
