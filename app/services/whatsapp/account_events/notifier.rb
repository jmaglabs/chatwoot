# Saves the state Meta sent about one subject and e-mails the administrators of the account when it
# changed. Two inboxes on the same WhatsApp account, a webhook sent again or a late one never repeat
# the e-mail: the row of the subject is locked and keeps the newest event.
class Whatsapp::AccountEvents::Notifier
  def initialize(channel:, business_account_id:, occurred_at:)
    @channel = channel
    @business_account_id = business_account_id.to_s
    @occurred_at = occurred_at
  end

  # subject: what it is about; kind: the text; state: what makes it a new notice.
  # options: active (false closes the notice), email, number_only, expires_at, repeat_after.
  # Returns false when a newer event of the same subject was already handled. The block runs only for the
  # newest event, under the same lock, so what it saves never loses to an older one.
  def record(subject:, kind:, state:, data: {}, **options)
    options = { active: true, email: true }.merge(options)
    notice = find_or_start(subject, kind, options[:number_only])
    notice.with_lock do
      next false if notice.occurred_at > @occurred_at

      changed = new_state?(notice, state, options[:repeat_after])
      notice.update!(kind: kind, state: state, data: data, active: options[:active], occurred_at: @occurred_at, expires_at: options[:expires_at])
      yield if block_given?
      deliver(notice) if changed && options[:active] && options[:email]
      true
    end
  end

  def current_state(subject)
    WhatsappAccountNotice.where(key(subject, nil)).pick(:state).presence
  end

  private

  def key(subject, number_only)
    { account_id: @channel.account_id, business_account_id: @business_account_id,
      phone_number_id: number_only ? @channel.provider_config['phone_number_id'].to_s : '', subject: subject.to_s.truncate(120) }
  end

  def find_or_start(subject, kind, number_only)
    WhatsappAccountNotice.create_or_find_by!(key(subject, number_only)) do |row|
      row.assign_attributes(kind: kind, state: '', occurred_at: Time.zone.at(0))
    end
  end

  def new_state?(notice, state, repeat_after)
    return true if notice.state != state || !notice.active

    repeat_after.present? && notice.occurred_at < @occurred_at - repeat_after
  end

  def deliver(notice)
    AdministratorNotifications::WhatsappAccountMailer.with(account: @channel.account).notice(notice.kind, notice.data, @channel.inbox).deliver_later
    notice.update!(notified_at: Time.current)
  end
end
