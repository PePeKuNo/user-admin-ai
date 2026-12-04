# Replaces ALL users with the ones from db/seeds/users.json (the task requires the
# submitted app to contain only these users). Sessions are removed by the FK cascade.
#
#   bin/rails db:seed                          # password "password" for everyone
#   SEED_PASSWORD=secret bin/rails db:seed

require "json"

records = JSON.parse(Rails.root.join("db/seeds/users.json").read)
password_digest = BCrypt::Password.create(ENV.fetch("SEED_PASSWORD", "password"))
now = Time.current

rows = records.map do |record|
  {
    name: record.fetch("full_name"),
    email_address: record.fetch("email").strip.downcase,
    job_position: record["job_position"],
    status: record.fetch("status"),
    last_seen_at: record["last_seen"],
    password_digest: password_digest,
    created_at: now,
    updated_at: now
  }
end

User.transaction do
  User.delete_all
  User.insert_all!(rows)
end

puts "Seeded #{User.count} users (#{User.blocked.count} blocked)."
