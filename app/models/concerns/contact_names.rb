# A contact has up to three names:
# - name: the person's name, as the team keeps it. It is the one used in messages and variables.
# - whatsapp_name: the name the person set on their own WhatsApp profile. Every received message
#   brings it, so it follows the profile; the team cannot edit it.
# - internal_name: how the team identifies the contact (a code, a nickname). Only agents see it:
#   it never goes to the customer, to message variables or to the widget.
module ContactNames
  extend ActiveSupport::Concern

  EXTRA_NAMES = %i[whatsapp_name internal_name].freeze

  included do
    before_validation :prepare_extra_names
  end

  # Keeps the name of the person's WhatsApp profile, without touching the contact's name.
  def remember_whatsapp_name!(value)
    value = clean_extra_name(value)
    return if value.blank? || whatsapp_name == value

    update!(whatsapp_name: value)
  end

  # The name to call the person by in messages. Who writes to a Facebook page is named by their id there
  # while Meta does not tell the name: that is no name to greet someone with.
  def real_name
    name unless named_by_facebook_id?
  end

  # The names only agents may see, for the dashboard events.
  def agent_names_data
    { internal_name: internal_name, whatsapp_name: whatsapp_name }
  end

  private

  def named_by_facebook_id?
    name.to_s.match?(/\A\d+\z/) &&
      contact_inboxes.joins(:inbox).exists?(source_id: name, inboxes: { channel_type: 'Channel::FacebookPage' })
  end

  def prepare_extra_names
    EXTRA_NAMES.each { |attribute| self[attribute] = clean_extra_name(self[attribute]) }
  end

  def clean_extra_name(value)
    value.to_s.squish.presence&.truncate(ApplicationRecord::MAX_STRING_COLUMN_LENGTH, omission: '')
  end
end
