require "test_helper"

class UserFilterTest < ActiveSupport::TestCase
  def ids(conditions, current_user: nil)
    UserFilter.new(conditions, current_user: current_user).apply.order(:id).ids
  end

  test "empty filter returns everyone" do
    assert_equal User.order(:id).ids, ids({})
  end

  test "status, case-insensitive regex and negation" do
    assert_equal [ users(:blocked).id ], ids({ status: "blocked" })
    assert_equal [ users(:one).id ].sort, ids({ email_regex: "^O" })
    assert_equal [ users(:one).id, users(:two).id ].sort, ids({ not_name_regex: "blocked" })
  end

  test "exclude current user and ids" do
    assert_not_includes ids({ exclude_current_user: true }, current_user: users(:one)), users(:one).id
    assert_equal [ users(:two).id ], ids({ ids: [ users(:two).id ] })
  end

  test "last seen range" do
    assert_equal [ users(:one).id ], ids({ last_seen_from: 2.hours.ago.utc.iso8601 })
    assert_equal [ users(:blocked).id ], ids({ last_seen_to: 36.hours.ago.utc.iso8601 })
  end

  test "\\b in a regex means a word boundary, like in most regex flavours" do
    assert_equal [ users(:one).id ], ids({ name_regex: "\\bone\\b" })
  end

  test "rejects unknown keys and bad values with a readable message" do
    assert_raises(UserFilter::Invalid) { UserFilter.new({ age: 30 }) }
    assert_raises(UserFilter::Invalid) { UserFilter.new({ status: "deleted" }) }
    assert_raises(UserFilter::Invalid) { UserFilter.new({ last_seen_from: "yesterday" }) }
    error = assert_raises(UserFilter::Invalid) { UserFilter.new({ email_regex: "([" }).run(&:count) }
    assert_match "regex", error.message
  end
end
