# Base of the three template webhooks: updates the template stored on the inbox at once, without
# waiting for the periodic sync.
class Whatsapp::AccountEvents::TemplateHandler < Whatsapp::AccountEvents::BaseHandler
  private

  def template_id
    value[:message_template_id].to_s
  end

  def subject(topic)
    "template:#{template_id}:#{topic}"
  end

  def template_data
    { name: value[:message_template_name].to_s.truncate(120), language: value[:message_template_language].to_s.truncate(20) }
  end

  # Yields the stored template; the block returns the new one, or nil to drop it.
  # Returns false when the inbox does not have this template yet.
  def update_stored_template
    found = channel.with_lock do
      templates = channel.message_templates
      index = templates.index { |template| template['id'].to_s == template_id } if templates.is_a?(Array)
      next false if index.nil?

      changed = yield(templates[index].dup)
      updated = templates.dup
      changed ? updated[index] = changed : updated.delete_at(index)
      channel.update_columns(message_templates: updated) # rubocop:disable Rails/SkipsModelValidations
      true
    end
    channel.account.update_cache_key('inbox') if found
    found
  end

  def sync_templates
    Channels::Whatsapp::TemplatesSyncJob.perform_later(channel)
  end
end
