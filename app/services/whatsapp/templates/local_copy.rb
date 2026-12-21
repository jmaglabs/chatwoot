# The copy of the Meta templates saved on the inbox (channel.message_templates), changed right after the screen
# creates, edits or deletes one, so the list shows it at once. The sync job that follows brings Meta's own copy.
# Templates belong to the WhatsApp Business Account: the other inboxes of this account with the same one change too.
class Whatsapp::Templates::LocalCopy
  def initialize(channel)
    @channel = channel
  end

  def find(template_id)
    Array(@channel.message_templates).find { |template| template.is_a?(Hash) && template['id'].to_s == template_id.to_s }
  end

  # Meta allows one template per name and language.
  def taken?(name, language)
    Array(@channel.message_templates).any? do |template|
      template.is_a?(Hash) && template['name'] == name.to_s.strip && template['language'] == language.to_s.strip
    end
  end

  def add(template)
    change { |templates| templates.reject { |item| item.is_a?(Hash) && item['id'].to_s == template['id'].to_s } + [template] }
  end

  def replace(template_id)
    change do |templates|
      templates.map { |item| item.is_a?(Hash) && item['id'].to_s == template_id.to_s ? yield(item.dup) : item }
    end
  end

  def remove(template_id)
    change { |templates| templates.reject { |item| item.is_a?(Hash) && item['id'].to_s == template_id.to_s } }
  end

  def sync_later
    channels.each { |channel| Channels::Whatsapp::TemplatesSyncJob.perform_later(channel) }
  end

  private

  def channels
    waba_id = @channel.provider_config['business_account_id']
    others = waba_id.present? ? Channel::Whatsapp.for_business_account(waba_id).where(account_id: @channel.account_id).where.not(id: @channel.id) : []
    [@channel, *others]
  end

  def change
    channels.each do |channel|
      channel.with_lock do
        updated = yield(Array(channel.message_templates).dup)
        channel.update_columns(message_templates: updated) # rubocop:disable Rails/SkipsModelValidations
      end
    end
    @channel.account.update_cache_key('inbox')
  end
end
