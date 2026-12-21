# Line of an attachment in the conversation transcript. Locations and contacts
# have no file, so a link to it would be empty.
module AttachmentLinkHelper
  def attachment_link(attachment)
    return location_line(attachment) if attachment.location?
    return contact_line(attachment) if attachment.contact?

    link_to(attachment.file.filename.to_s, attachment.file_url, target: '_blank', rel: 'noopener')
  end

  private

  def location_line(attachment)
    coordinates = [attachment.coordinates_lat, attachment.coordinates_long].map { |value| value.to_d.to_s('F') }.join(',')
    link = link_to(attachment.fallback_title.presence || coordinates, "https://maps.google.com/?q=#{coordinates}", target: '_blank', rel: 'noopener')
    safe_join([I18n.t('shared_attachments.location'), ': ', link])
  end

  def contact_line(attachment)
    name = (attachment.meta || {}).values_at('firstName', 'lastName').compact_blank.join(' ')
    "#{I18n.t('shared_attachments.contact')}: #{[name, attachment.fallback_title].compact_blank.join(', ')}"
  end
end
