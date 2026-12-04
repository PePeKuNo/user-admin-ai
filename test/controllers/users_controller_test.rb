require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:one) }

  test "anonymous user is sent to login" do
    get users_path
    assert_redirected_to new_session_path
  end

  test "index lists users sorted by last seen" do
    sign_in_as @user
    get root_path

    assert_response :success
    assert_select "tbody tr", 3
    assert_select "tbody tr:first-child td", text: /User One/
    assert_select "tbody button", 0
  end

  test "blocking yourself sends you to login on the next request" do
    sign_in_as @user
    post users_block_path, params: { user_ids: [ @user.id, users(:two).id ] }

    assert_redirected_to users_path
    assert @user.reload.blocked?
    assert users(:two).reload.blocked?

    follow_redirect!
    assert_redirected_to new_session_path
    assert_equal "Your account is blocked.", flash[:alert]
  end

  test "unblock" do
    sign_in_as @user
    delete users_block_path, params: { user_ids: [ users(:blocked).id ] }

    assert users(:blocked).reload.active?
    assert_equal "1 user unblocked.", flash[:notice]
  end

  test "delete removes rows; deleted current user is sent to login" do
    sign_in_as @user

    assert_difference "User.count", -2 do
      delete users_path, params: { user_ids: [ @user.id, users(:two).id ] }
    end

    follow_redirect!
    assert_redirected_to new_session_path
  end

  test "action without selection shows an error" do
    sign_in_as @user
    post users_block_path

    assert_redirected_to users_path
    assert_equal "Select at least one user.", flash[:alert]
  end
end

class UsersBlockedWhileWatchingTest < ActionDispatch::IntegrationTest
  test "user blocked by someone else is not kicked until the next request, and that request does nothing" do
    sign_in_as users(:one)
    get users_path
    assert_response :success

    users(:one).update!(status: "blocked") # blocked from another browser

    delete users_block_path, params: { user_ids: [ users(:blocked).id ] }

    assert_redirected_to new_session_path
    assert_equal "Your account is blocked.", flash[:alert]
    assert users(:blocked).reload.blocked?, "the action of a blocked user must not run"
  end
end
