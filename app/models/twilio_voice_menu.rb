# == Schema Information
#
# Table name: twilio_voice_menus
#
#  id              :bigint           not null, primary key
#  fallback        :jsonb            not null
#  greeting        :text             default(""), not null
#  max_attempts    :integer          default(3), not null
#  name            :string(60)       not null
#  options         :jsonb            not null
#  timeout_seconds :integer          default(5), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#
# Indexes
#
#  index_twilio_voice_menus_on_account_id_and_name  (account_id,name) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#

# A menu by keys (URA) of the "Ligação (Twilio)" inboxes of an account (JMAG Labs fork). The inbox chooses which
# menu answers in Channel::TwilioVoice#menu_settings; TwilioVoice::MenuFlow plays it during the call.
#
#   greeting         what the customer hears (spoken by Twilio <Say>, escaped)
#   options          [{ 'digit' => '1', 'label' => 'Vendas', 'action' => 'team', 'target_id' => 5, 'message' => '' }]
#   timeout_seconds  how long it waits for a key after the greeting
#   max_attempts     how many times it plays the greeting when nothing or a wrong key comes
#   fallback         what happens after the last attempt: { 'action' => 'inbox', 'target_id' => nil, 'message' => '' }
#
# Actions of a key:
#   inbox    rings every agent of the inbox, like a call without menu
#   team     rings the team members who have the inbox; the conversation goes to the team
#   agent    rings one person who has the inbox
#   ai       passes the call to "Atendimento por voz com IA" of the inbox, when it is ready
#   menu     opens another menu
#   message  says a message and hangs up
#   voicemail  the customer leaves a recorded message (optional `message` is said before the beep); the call counts as
#              missed so the team calls back, and the recording plays in the call like any other
#   forward  calls an external `number` (E.164) with the inbox number as caller ID; Twilio charges those minutes
#   repeat   plays this menu again
# A target that is gone at call time (team, person or menu deleted) never drops the call: it rings the inbox.
# greeting_audio: an own recording (mp3/wav) played instead of the greeting text, which stays as its transcript.
class TwilioVoiceMenu < ApplicationRecord
  logs_activity name: :name

  ACTIONS = %w[inbox team agent ai menu message voicemail forward repeat].freeze
  FALLBACK_ACTIONS = (ACTIONS - %w[repeat]).freeze
  TARGET_ACTIONS = %w[team agent menu].freeze
  DIGITS = ('0'..'9').to_a.freeze
  TIMEOUT_SECONDS = (3..15)
  MAX_ATTEMPTS = (1..5)
  MAX_GREETING = 1000
  MAX_LABEL = 40
  MAX_MESSAGE = 500
  MESSAGE_ACTIONS = %w[message voicemail].freeze
  PHONE_NUMBER = /\A\+[1-9]\d{7,14}\z/
  AUDIO_TYPES = %w[audio/mpeg audio/mp3 audio/wav audio/x-wav audio/wave].freeze
  MAX_AUDIO_BYTES = 5.megabytes
  DEFAULT_FALLBACK = { 'action' => 'inbox', 'target_id' => nil, 'message' => '', 'number' => '' }.freeze

  belongs_to :account
  has_one_attached :greeting_audio

  validates :name, presence: true, length: { maximum: 60 }, uniqueness: { scope: :account_id, case_sensitive: false }
  validates :greeting, presence: true, length: { maximum: MAX_GREETING }
  validates :timeout_seconds, inclusion: { in: TIMEOUT_SECONDS }
  validates :max_attempts, inclusion: { in: MAX_ATTEMPTS }
  validate :options_valid
  validate :fallback_valid
  validate :greeting_audio_valid

  before_validation :normalize_fields
  before_destroy :release_inboxes

  # The option of a key, nil when the menu has none for it.
  def option_for(digit)
    options.find { |option| option['digit'] == digit.to_s }
  end

  # A copy with "(cópia)" in the name, never saved over another menu.
  def duplicate!(suffix)
    name = unique_copy_name(suffix)
    copy = self.class.new(account: account, name: name, greeting: greeting, timeout_seconds: timeout_seconds,
                          max_attempts: max_attempts, options: options.deep_dup, fallback: fallback.deep_dup)
    # Its own file: removing the audio of one menu never takes it from the other.
    if greeting_audio.attached?
      copy.greeting_audio.attach(io: StringIO.new(greeting_audio.download), filename: greeting_audio.filename.to_s,
                                 content_type: greeting_audio.content_type)
    end
    copy.save!
    copy
  end

  # Public link Twilio fetches for <Play>; nil without an own recording.
  def greeting_audio_url
    return unless greeting_audio.attached?

    ActiveStorage::Current.url_options = Rails.application.routes.default_url_options if ActiveStorage::Current.url_options.blank?
    greeting_audio.blob.url
  end

  def greeting_audio_payload
    return unless greeting_audio.attached?

    { filename: greeting_audio.filename.to_s, byte_size: greeting_audio.byte_size }
  end

  # Inboxes that answer with this menu, during or after the working hours.
  def inboxes
    account.inboxes.where(channel_type: 'Channel::TwilioVoice', channel_id: channels_using.map(&:id))
  end

  # Other menus of the account with a key (or the fallback) that opens this one.
  def menus_pointing
    self.class.where(account_id: account_id).where.not(id: id).select do |menu|
      (menu.options + [menu.fallback]).any? { |step| step['action'] == 'menu' && step['target_id'] == id }
    end
  end

  def self.normalize_step(raw, allowed)
    raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    raw = raw.stringify_keys
    action = raw['action'].to_s
    {
      'action' => action.presence_in(allowed) || action.presence,
      'target_id' => TARGET_ACTIONS.include?(action) ? raw['target_id'].presence&.to_i : nil,
      'message' => MESSAGE_ACTIONS.include?(action) ? raw['message'].to_s.squish.first(MAX_MESSAGE) : '',
      'number' => action == 'forward' ? normalize_number(raw['number']) : ''
    }
  end

  # "+55 (11) 99999-0000" -> "+5511999990000"; without "+" it is kept as typed and fails the validation.
  def self.normalize_number(value)
    value = value.to_s.strip
    value.start_with?('+') ? "+#{value.delete('^0-9')}" : value.delete(' ')
  end

  private

  def channels_using
    Channel::TwilioVoice.where(account_id: account_id).select { |channel| channel.menu_ids.include?(id) }
  end

  # A deleted menu never leaves an inbox pointing at nothing: the main menu turns the menu off (the inbox works as
  # without menu) and the after-hours menu goes back to "the same menu". Keys of other menus that opened it ring the
  # inbox at call time (TwilioVoice::MenuFlow).
  def release_inboxes
    channels_using.each do |channel|
      settings = channel.menu.to_h
      settings = TwilioVoice::MenuSettings::DEFAULTS.dup if settings['menu_id'] == id
      settings = settings.merge('after_hours' => 'same', 'after_hours_menu_id' => nil) if settings['after_hours_menu_id'] == id
      # Straight to the column: the inbox still points to this menu until the row is gone.
      channel.update_columns(menu_settings: TwilioVoice::MenuSettings.normalize(settings), updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def normalize_fields
    self.name = name.to_s.squish.presence
    self.greeting = greeting.to_s.strip.first(MAX_GREETING)
    self.options = Array(options).filter_map { |option| normalize_option(option) }.sort_by { |option| option['digit'] }
    self.fallback = DEFAULT_FALLBACK.merge(self.class.normalize_step(fallback.presence || DEFAULT_FALLBACK, FALLBACK_ACTIONS))
  end

  def normalize_option(option)
    option = option.respond_to?(:to_unsafe_h) ? option.to_unsafe_h : option
    return unless option.is_a?(Hash)

    option = option.stringify_keys
    { 'digit' => option['digit'].to_s.strip, 'label' => option['label'].to_s.squish.first(MAX_LABEL) }
      .merge(self.class.normalize_step(option, ACTIONS))
  end

  def options_valid
    digits = options.pluck('digit')
    errors.add(:options, :blank) if options.empty?
    errors.add(:options, :invalid, message: 'invalid_digit') unless (digits - DIGITS).empty?
    errors.add(:options, :taken, message: 'repeated_digit') if digits.uniq.size != digits.size
    errors.add(:options, :invalid, message: 'blank_label') if options.any? { |option| option['label'].blank? }
    options.each { |option| step_valid(:options, option, ACTIONS) }
  end

  def fallback_valid
    step_valid(:fallback, fallback, FALLBACK_ACTIONS)
  end

  def step_valid(attr, step, allowed)
    return errors.add(attr, :invalid, message: 'invalid_action') unless allowed.include?(step['action'])

    problem = content_problem(step)
    return errors.add(attr, :invalid, message: problem) if problem
    return unless TARGET_ACTIONS.include?(step['action'])

    errors.add(attr, :invalid, message: "invalid_#{step['action']}") unless target_of_account?(step['action'], step['target_id'])
  end

  def content_problem(step)
    case step['action']
    when 'message' then 'blank_message' if step['message'].blank?
    when 'forward' then 'invalid_number' unless PHONE_NUMBER.match?(step['number'].to_s)
    end
  end

  def greeting_audio_valid
    return unless greeting_audio.attached?

    errors.add(:greeting_audio, :invalid, message: 'invalid_audio_type') unless AUDIO_TYPES.include?(greeting_audio.content_type)
    errors.add(:greeting_audio, :invalid, message: 'audio_too_large') if greeting_audio.byte_size > MAX_AUDIO_BYTES
  end

  def target_of_account?(action, target_id)
    return false if target_id.blank?

    case action
    when 'team' then account.teams.exists?(id: target_id)
    when 'agent' then account.account_users.exists?(user_id: target_id)
    when 'menu' then target_id == id || self.class.exists?(id: target_id, account_id: account_id)
    end
  end

  def unique_copy_name(suffix)
    base = "#{name.first(60 - suffix.size - 1)} #{suffix}"
    taken = self.class.where(account_id: account_id).pluck(:name).map(&:downcase)
    candidate = base
    number = 2
    while taken.include?(candidate.downcase)
      candidate = "#{base.first(60 - number.to_s.size - 1)} #{number}"
      number += 1
    end
    candidate
  end
end
