require "test_helper"

class ChatTest < ActiveSupport::TestCase
  setup do
    @chat = users(:one).chats.create!
    @default_factory = Chat.client_factory
  end

  teardown { Chat.client_factory = @default_factory }

  def with_fake(*responses)
    fake = FakeAI.new(*responses)
    Chat.client_factory = -> { fake }
    fake
  end

  def tool_messages(request) = request[:messages].select { |m| m[:role] == "tool" }

  test "counts come from the database tool, and history is stored for replay" do
    fake = with_fake(FakeAI.tool_call("count_users", { filter: { status: "blocked" } }), FakeAI.text("1 user is blocked."))

    reply = @chat.ask("How many users are blocked?")

    assert_equal "1 user is blocked.", reply.text
    tool_result = tool_messages(fake.requests.last).first
    assert_equal "call_count_users", tool_result[:tool_call_id]
    assert_equal 1, JSON.parse(tool_result[:content])["count"]
    assert_equal "system", fake.requests.first[:messages].first[:role]
    assert_equal 4, @chat.reload.messages.size
    assert_equal [ { role: "user", text: "How many users are blocked?" }, { role: "assistant", text: "1 user is blocked." } ], @chat.transcript
  end

  test "provider extras on tool calls (Gemini thought signatures) are sent back unchanged" do
    fake = with_fake(FakeAI.tool_call("count_users", { filter: {} }), FakeAI.text("3."))
    @chat.ask("How many?")

    assistant = fake.requests.last[:messages].find { |m| m[:role] == "assistant" }
    assert_equal "sig-call_count_users", assistant[:tool_calls].first[:extra_content][:google][:thought_signature]
    assert_not assistant.key?(:content), "nil fields are dropped"
  end

  test "next question replays the stored history" do
    with_fake(FakeAI.text("Hi."))
    @chat.ask("Hello")
    fake = with_fake(FakeAI.text("Still here."))
    @chat.ask("Again")

    sent = fake.requests.first[:messages].drop(1)
    assert_equal [ "user", "assistant", "user" ], sent.map { |m| m[:role].to_s }
    assert_equal "Hello", sent.first[:content]
  end

  test "bad tool input goes back to the model as an error" do
    fake = with_fake(FakeAI.tool_call("count_users", { filter: { age: 3 } }), FakeAI.text("No age field."))
    @chat.ask("How many users are 30?")

    assert_match "Unknown filter keys", tool_messages(fake.requests.last).first[:content]
  end

  test "select and filter return table actions" do
    fake = FakeAI.new(
      FakeAI.tool_call("filter_table", { filter: { status: "active" }, label: "active users" }, id: "t1"),
      FakeAI.tool_call("select_users_in_table", { filter: { email_regex: "^[ob]" }, mode: "replace" }, id: "t2"),
      FakeAI.text("Done.")
    )
    Chat.client_factory = -> { fake }
    reply = @chat.ask("Show active users and select e-mails starting with o or b")

    assert_equal [ { type: "filter" }, { type: "select", mode: "replace", ids: [ users(:one).id ] } ], reply.actions
    assert_equal "active users", @chat.reload.table_filter["label"]
    assert_equal [ users(:one), users(:two) ].map(&:id).sort, @chat.table_scope.ids.sort
  end

  test "show_all removes the table filter" do
    @chat.update!(table_filter: { "conditions" => { "status" => "blocked" }, "label" => "x" })
    with_fake(FakeAI.tool_call("filter_table", { filter: {}, label: "all", show_all: true }), FakeAI.text("Showing everyone."))
    @chat.ask("Show everyone")

    assert_nil @chat.reload.table_filter
  end

  test "group users" do
    result, = Chat::Toolbox.new(@chat).call("group_users", { "filter" => {}, "group_by" => "status" })
    assert_equal [ { value: "active", count: 2 }, { value: "blocked", count: 1 } ], result[:groups]
  end

  test "list users is sorted and reports the total" do
    result, = Chat::Toolbox.new(@chat).call("list_users", { "filter" => {}, "sort_by" => "last_seen_at", "sort_direction" => "asc", "limit" => 2 })
    assert_equal 3, result[:total]
    assert_equal [ "Blocked User", "User Two" ], result[:users].map { |u| u[:name] }
  end

  test "missing API key is reported as not configured" do
    Chat.client_factory = @default_factory
    ENV.delete("AI_API_KEY") if (saved = ENV["AI_API_KEY"])
    assert_raises(Chat::NotConfigured) { @chat.ask("hi") }
  ensure
    ENV["AI_API_KEY"] = saved if saved
  end
end
