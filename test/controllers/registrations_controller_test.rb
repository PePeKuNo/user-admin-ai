require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  test "registers right away and signs in" do
    assert_difference "User.count", 1 do
      post registration_path, params: { user: { name: "New", email_address: "new@example.com", password: "1" } }
    end

    assert_redirected_to root_path
    assert_match "Registration successful", flash[:notice]
    follow_redirect!
    assert_response :success
  end

  test "duplicate e-mail is reported via the unique index" do
    assert_no_difference "User.count" do
      post registration_path, params: { user: { name: "Dup", email_address: "One@Example.com", password: "1" } }
    end

    assert_response :unprocessable_content
    assert_match "is already registered", response.body
  end

  test "deleted user can register again" do
    users(:one).destroy

    assert_difference "User.count", 1 do
      post registration_path, params: { user: { name: "Back", email_address: "one@example.com", password: "1" } }
    end
  end
end
