class User < ApplicationRecord
  LAST_SEEN_PRECISION = 1.minute

  has_secure_password
  has_many :sessions, dependent: :delete_all
  has_many :chats, dependent: :delete_all

  enum :status, { active: "active", blocked: "blocked" }, default: :active, validate: true

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :name, with: ->(n) { n.squish }

  # Uniqueness of e-mail is NOT validated here on purpose: the unique index
  # index_users_on_lower_email_address enforces it (see RegistrationsController).
  validates :name, presence: true
  validates :email_address, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }

  scope :by_last_seen, -> { order(arel_table[:last_seen_at].desc.nulls_last, :id) }

  def mark_seen(force: false)
    return unless force || last_seen_at.nil? || last_seen_at < LAST_SEEN_PRECISION.ago

    update_column(:last_seen_at, Time.current)
  end
end
