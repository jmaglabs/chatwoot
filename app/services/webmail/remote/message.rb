# One email read from a folder of the provider, without saving it in Chatwoot.
# Its payload has the shape of a conversation message, so the Webmail shows it
# with the same card.
class Webmail::Remote::Message
  include MailboxInlineAttachmentHelper

  # Raw size: about 25 MB of files.
  MAX_SIZE = 35.megabytes
  MAX_INLINE_IMAGES = 5.megabytes
  INLINE_IMAGE_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze

  attr_reader :mail

  def initialize(inbox, folder, id)
    @inbox = inbox
    @folder = folder
    @id = id
    @uid_validity, @uid = id.split('-').map(&:to_i)
  end

  def load
    raw = Webmail::Remote::Client.open(@inbox) { |client| read(client) }
    @mail = Mail.read_from_string(raw)
    self
  end

  def presenter
    @presenter ||= MailPresenter.new(mail, @inbox.account)
  end

  def payload
    Webmail::Remote::Text.clean(
      id: @id, message_type: 0, private: false, created_at: @date, content: text, sender: sender, attachments: [],
      content_attributes: { email: email }, unread: @unread, remote_attachments: remote_attachments
    )
  end

  # { filename:, content: } of the file in this position of the email.
  def file(index)
    attachment = files[index] || missing!
    { filename: file_name(attachment, index), content: attachment.decoded.to_s }
  end

  # The provider keeps what this account sent among the other emails.
  def sent_by_inbox?
    [@inbox.channel.email, @inbox.channel.imap_login].compact_blank.any? { |address| address.casecmp?(presenter.original_sender.to_s) }
  end

  private

  def read(client)
    mailbox = client.examine(@folder.imap_name)
    # The folder was recreated: the same number is another email now.
    missing! if mailbox.uid_validity != @uid_validity

    summary = client.uid_fetch(@uid, %w[UID FLAGS INTERNALDATE RFC822.SIZE]).first || missing!
    raise Webmail::Remote::Error, :remote_message_too_big if summary.rfc822_size.to_i > MAX_SIZE

    @date = summary.internaldate.to_i
    @unread = summary.flags.exclude?(:Seen)
    client.uid_fetch(@uid, 'BODY.PEEK[]').first&.attr&.dig('BODY[]') || missing!
  end

  def missing!
    raise Webmail::Remote::Error, :remote_message_missing
  end

  # The presenter puts the reply address in "from"; here it is who sent it.
  def email
    presenter.serialized_data.merge(from: from.pluck(:email).compact, html_content: html_with_images)
  end

  def text
    presenter.text_content[:reply] || presenter.html_content[:reply]
  end

  def from
    @from ||= Webmail::Remote::MessageRow.addresses(Array.wrap(mail[:from]).first)
  end

  def sender
    from.first && { name: from.first[:name].presence || from.first[:email], email: from.first[:email] }
  end

  def files
    @files ||= presenter.mail_attachments.to_a
  end

  def remote_attachments
    html_with_images
    files.each_with_index.filter_map do |file, index|
      next if @embedded.include?(file)

      { index: index, name: file_name(file, index), size: file.decoded.to_s.bytesize, content_type: file.mime_type }
    end
  end

  def file_name(file, index)
    Webmail::Remote::Text.clean(file.filename).presence || I18n.t('webmail.remote_attachment', number: index + 1)
  end

  # Images shown inside the text go along with it. The ones that do not fit stay
  # in the list of attachments.
  def html_with_images
    @html_with_images ||= begin
      html = Webmail::Remote::Text.clean(presenter.html_content)
      @embedded = []
      room = MAX_INLINE_IMAGES
      inline_images(html[:full]).each do |image|
        content = image.decoded.to_s
        next if content.bytesize > room

        room -= content.bytesize
        @embedded << image
        embed(html, image, content)
      end
      html
    end
  end

  def inline_images(html)
    return [] if html.blank?

    files.select do |file|
      INLINE_IMAGE_TYPES.include?(file.mime_type.to_s.downcase) && file.cid.present? && cid_url_patterns_for(file.cid).any? { |url| html.match?(url) }
    end
  end

  def embed(html, image, content)
    source = "data:#{image.mime_type.downcase};base64,#{Base64.strict_encode64(content)}"
    html[:full] = cid_url_patterns_for(image.cid).reduce(html[:full]) { |text, url| text.gsub(url) { source } }
  end
end
