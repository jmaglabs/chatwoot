# A WhatsApp group of a WAHA inbox is one contact ("<id>@g.us", named after the group) with one conversation,
# flagged group_chat. Who wrote each message goes in the message (group_sender), so the members of the group
# do not become contacts of the account.
class Whatsapp::Waha::GroupResolver
  LID_CACHE_TTL = 1.day

  # Name of the group, from a group.v2.join or group.v2.update event ({ 'id' => ..., 'subject' => ... }).
  def self.rename(channel, group)
    return unless group.is_a?(Hash) && Whatsapp::Waha::ChatId.group?(group['id'])

    subject = group['subject'].to_s.strip.first(255)
    contact = channel.inbox.contact_inboxes.find_by(source_id: group['id'])&.contact
    contact.update!(name: subject) if contact && subject.present? && contact.name != subject
  end

  def initialize(channel:, group_id:)
    @channel = channel
    @inbox = channel.inbox
    @group_id = group_id
  end

  def perform
    contact_inbox = @inbox.contact_inboxes.find_by(source_id: @group_id) || ContactInboxWithContactBuilder.new(
      inbox: @inbox, source_id: @group_id,
      contact_attributes: { name: subject || placeholder_name, additional_attributes: { 'whatsapp_group' => true } }
    ).perform
    name_group(contact_inbox.contact)
    contact_inbox
  end

  # { 'name' => push name, 'phone' => '+5511...' } of the member who wrote a group message; blank values are left out.
  def sender(payload)
    data = payload['_data'].is_a?(Hash) ? payload['_data'] : {}
    phone = member_phone(participant_of(payload, data))
    { 'name' => push_name(data), 'phone' => phone && "+#{phone}" }.compact
  end

  private

  # The member id: "participant" in WAHA's own shape, else where each engine keeps it.
  def participant_of(payload, data)
    [payload['participant'], data.dig('Info', 'Sender'), data.dig('key', 'participant'), data['author']]
      .find { |id| id.is_a?(String) && id.present? }
  end

  def push_name(data)
    name = [data['notifyName'], data['pushName'], data.dig('Info', 'PushName')].find(&:present?)
    name.to_s.strip.first(255).presence
  end

  # A group first seen while WAHA could not tell its name keeps the number until the name is known.
  def name_group(contact)
    return unless contact.name.blank? || contact.name == placeholder_name

    name = subject
    contact.update!(name: name) if name.present?
  end

  def placeholder_name
    @group_id.split('@').first
  end

  # GET /api/{session}/groups/{id}: the shape depends on the WAHA engine (WEBJS, NOWEB, GOWS).
  def subject
    return @subject if defined?(@subject)

    info = Whatsapp::Waha::Client.new.group(@channel.provider_config['session'], @group_id)
    @subject = group_subject(info)
  rescue Whatsapp::Waha::Client::Error => e
    Rails.logger.warn "[WAHA] Could not read group name for channel #{@channel.id}: #{e.message}"
    @subject = nil
  end

  def group_subject(info)
    return unless info.is_a?(Hash)

    value = info['subject'] || info['Subject'] || info['name'] || info['Name'] ||
            info.dig('groupMetadata', 'subject') || info.dig('GroupName', 'Name')
    value.to_s.strip.first(255).presence
  end

  def member_phone(participant)
    return if participant.blank?

    Whatsapp::Waha::ChatId.phone(participant) || (lid_phone(participant) if Whatsapp::Waha::ChatId.lid?(participant))
  end

  # WhatsApp hides the phone of most group members behind a lid; WAHA maps it back when it knows it.
  def lid_phone(lid)
    Rails.cache.fetch("waha:lid-phone:#{@channel.id}:#{lid}", expires_in: LID_CACHE_TTL, skip_nil: true) do
      response = Whatsapp::Waha::Client.new.phone_number_for_lid(@channel.provider_config['session'], lid)
      Whatsapp::Waha::ChatId.phone(response['pn']) if response.is_a?(Hash)
    end
  rescue Whatsapp::Waha::Client::Error => e
    Rails.logger.warn "[WAHA] Could not resolve lid for channel #{@channel.id}: #{e.message}"
    nil
  end
end
