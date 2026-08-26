class Device < ApplicationRecord
  belongs_to :user
  has_many :sim_cards, dependent: :destroy

  validates :name, presence: true
  validates :platform, presence: true

  before_validation :generate_token, on: :create

  # The plaintext device token is only available in-memory right after
  # generation (it lives on the phone; the server keeps only a SHA256 digest).
  attr_reader :token

  # The app checks in (any device API call) every ~5 min while awake; in Doze
  # Android throttles its allow-while-idle alarm to roughly one per 9 min, so
  # the window has to cover two missed ticks. FCM wakes still deliver instantly
  # regardless of this indicator.
  ONLINE_WINDOW = 15.minutes

  def online?
    last_seen_at.present? && last_seen_at > ONLINE_WINDOW.ago
  end

  def self.find_by_token(raw)
    return nil if raw.blank?
    find_by(token_digest: digest(raw))
  end

  def self.digest(raw)
    Digest::SHA256.hexdigest(raw)
  end

  # Rotates the device token, returning the new plaintext once.
  def regenerate_token!
    generate_token
    save!
    @token
  end

  def touch_seen!(app_version: nil)
    update_columns(
      last_seen_at: Time.current,
      app_version: app_version.presence || self.app_version,
      updated_at: Time.current
    )
  end

  private

  def generate_token
    @token = "dev_#{SecureRandom.urlsafe_base64(32)}"
    self.token_digest = Device.digest(@token)
  end
end
