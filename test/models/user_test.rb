require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "database unique index rejects duplicate e-mail regardless of case" do
    assert_raises(ActiveRecord::RecordNotUnique) do
      User.insert_all!([ { name: "Dup", email_address: "ONE@example.com", password_digest: "x",
                           created_at: Time.current, updated_at: Time.current } ])
    end
  end

  test "one-character password is accepted" do
    assert User.new(name: "A", email_address: "a@example.com", password: "1").valid?
  end

  test "empty password is rejected" do
    assert_not User.new(name: "A", email_address: "a@example.com", password: "").valid?
  end

  test "sorted by last seen, most recent first" do
    assert_equal [ users(:one), users(:two), users(:blocked) ], User.by_last_seen.to_a
  end
end
