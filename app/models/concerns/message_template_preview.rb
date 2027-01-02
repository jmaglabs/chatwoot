# Keeps, on each message sent by a WhatsApp template, a copy of the title, body, footer and
# buttons the customer received, so the conversation stays right after the template is edited or
# deleted at Meta. Include it after Liquidable: the copy needs the rendered variables.
module MessageTemplatePreview
  extend ActiveSupport::Concern

  KEY = 'template_preview'.freeze
  CHANNELS = %w[Channel::Whatsapp Channel::TwilioSms].freeze
  # In the title of a copy: the conversation shows its media only when asked.
  MEDIA_ON_CLICK = { 'load' => 'click' }.freeze

  included do
    before_create :store_template_preview
    before_create :keep_template_preview_images_as_links, if: :machine_written
  end

  # nil when the message is not a template. Messages from before the copy existed are rebuilt from the
  # inbox templates, and get only the template name when it is gone or its text is another one now.
  def template_preview
    return unless template_message?

    additional_attributes[KEY].presence || legacy_template_preview
  end

  # For the message payloads: the key is only there when there is something to show.
  def template_preview_data
    { template_preview: template_preview }.compact
  end

  private

  # Always server built: a copy that came with the request is discarded.
  def store_template_preview
    return unless additional_attributes.is_a?(Hash)

    preview = template_preview_service.perform if template_message? && whatsapp_template_inbox?
    self.additional_attributes = additional_attributes.except(KEY).merge({ KEY => preview }.compact_blank)
  rescue StandardError => e
    # The copy is only for display: it must never stop the message. The one of the request goes all the same.
    self.additional_attributes = additional_attributes.except(KEY)
    Rails.logger.warn("[TEMPLATE PREVIEW] Inbox #{inbox_id}: copy not stored (#{e.class})")
  end

  # In a machine-written text (MachineWrittenText) an image stays a link in the texts of the copy too, whatever
  # the template and its values put side by side, and the media of the title waits to be asked for. Its copy is
  # always stored, at least with the name of the template, so that it is never rebuilt later from the values
  # (legacy_template_preview).
  def keep_template_preview_images_as_links
    return unless additional_attributes.is_a?(Hash) && template_message?

    preview = additional_attributes[KEY].presence || additional_attributes['template_params'].slice('name', 'language').compact_blank
    self.additional_attributes = additional_attributes.merge(KEY => media_on_click(without_images(preview)))
  end

  # The address of the media of the title comes with the values: the copy keeps it, marked.
  def media_on_click(preview)
    header = preview['header']
    return preview unless header.is_a?(Hash) && header['url']

    preview.merge('header' => header.merge(MEDIA_ON_CLICK))
  end

  # The links of the copy (the media of the title, a button) stay as they are.
  def without_images(value)
    case value
    when String then value.gsub(MachineWrittenText::MARKDOWN_IMAGE, '')
    when Hash then value.to_h { |key, item| [key, key == 'url' ? item : without_images(item)] }
    when Array then value.map { |item| without_images(item) }
    else value
    end
  end

  def legacy_template_preview
    return template_preview_service.badge unless whatsapp_template_inbox?

    preview = template_preview_service.perform
    preview && same_template_text?(preview['body']) ? preview : template_preview_service.badge
  rescue StandardError => e
    Rails.logger.warn("[TEMPLATE PREVIEW] Message #{id}: not rebuilt (#{e.class})")
    { 'name' => additional_attributes.dig('template_params', 'name').to_s }
  end

  # The params come first: they cost nothing, and most messages stop there.
  def template_message?
    params = additional_attributes.is_a?(Hash) ? additional_attributes['template_params'] : nil
    return false unless params.is_a?(Hash) && params['name'].present?

    visible_to_customer? && CHANNELS.include?(template_inbox&.channel_type)
  end

  def visible_to_customer?
    (outgoing? || template?) && !private? && !content_attributes&.dig('deleted')
  end

  # Lists load one of the two beforehand: use the one that is there, so each message does not query it again.
  def template_inbox
    association(:inbox).loaded? ? inbox : conversation&.inbox
  end

  def whatsapp_template_inbox?
    template_inbox.channel_type == 'Channel::Whatsapp'
  end

  def template_preview_service
    Whatsapp::TemplatePreviewService.new(channel: template_inbox.channel, template_params: additional_attributes['template_params'])
  end

  # Sending drops some characters and extra spaces from the variables, so the comparison ignores them.
  def same_template_text?(body)
    [body, content].map { |text| text.to_s.gsub(/[<>"'\s]/, '') }.uniq.one?
  end
end
