class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :name, null: false
      t.string :email_address, null: false
      t.string :password_digest, null: false
      t.string :job_position
      t.string :status, null: false, default: "active"
      t.datetime :last_seen_at

      t.timestamps
    end

    # E-mail uniqueness is guaranteed by the database itself, case-insensitively,
    # no matter how many sources write into the table at the same time.
    add_index :users, "lower(email_address)", unique: true, name: "index_users_on_lower_email_address"
    add_index :users, :last_seen_at
    add_check_constraint :users, "status IN ('active', 'blocked')", name: "users_status_check"
  end
end
