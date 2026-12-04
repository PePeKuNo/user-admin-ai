require "test_helper"

class Chats::MessagesControllerTest < ActionDispatch::IntegrationTest
  setup { @default_factory = Chat.client_factory }
  teardown { Chat.client_factory = @default_factory }

  test "answers as JSON" do
    fake = FakeAI.new(FakeAI.text("3 users."))
    Chat.client_factory = -> { fake }
    sign_in_as users(:one)

    post chat_messages_path, params: { content: "How many users?" }, as: :json

    assert_response :success
    assert_equal "3 users.", response.parsed_body["reply"]
  end

  test "anonymous JSON request gets the login url" do
    post chat_messages_path, params: { content: "hi" }, as: :json

    assert_response :unauthorized
    assert_equal new_session_path, response.parsed_body["redirect_to"]
  end

  test "blocked user asking a question is sent to login with a message" do
    sign_in_as users(:one)
    users(:one).blocked!

    post chat_messages_path, params: { content: "hi" }, as: :json

    assert_response :unauthorized
    assert_equal "Your account is blocked.", flash[:alert]
  end

  test "AI service errors become readable messages" do
    Chat.client_factory = -> { FakeAI.new(OpenAI::Errors::APIConnectionError.new(url: URI("https://example.test"))) }
    sign_in_as users(:one)

    post chat_messages_path, params: { content: "hi" }, as: :json

    assert_response :service_unavailable
    assert_match "Can't reach", response.parsed_body["error"]
  end
end
