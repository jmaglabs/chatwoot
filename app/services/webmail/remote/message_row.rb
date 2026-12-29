# What the list shows of one email: only its main headers were read.
class Webmail::Remote::MessageRow
  def self.addresses(field)
    return [] if field.blank?
    # A broken header has no addresses to read, only its text.
    return [{ name: Webmail::Remote::Text.clean(field.decoded), email: nil }] unless field.respond_to?(:addrs)

    field.addrs.map { |address| { name: Webmail::Remote::Text.clean(address.display_name), email: Webmail::Remote::Text.clean(address.address) } }
  end

  def initialize(data, mail, uid_validity)
    @data = data
    @mail = mail
    @uid_validity = uid_validity
  end

  def as_json(*)
    {
      id: "#{@uid_validity}-#{@data.uid}",
      subject: Webmail::Remote::Text.clean(MailPresenter.new(@mail).subject),
      from: self.class.addresses(first_field(:from)).first,
      to: self.class.addresses(first_field(:to)),
      date: @data.internaldate.to_i,
      unread: @data.flags.exclude?(:Seen),
      has_attachments: attachments?
    }
  end

  private

  def first_field(name)
    Array.wrap(@mail[name]).first
  end

  # Only the structure of the whole email would tell for sure, and one odd
  # email there breaks the answer of the whole page.
  def attachments?
    type = @mail.mime_type.to_s
    type == 'multipart/mixed' || (type.present? && !type.start_with?('text/', 'multipart/'))
  end
end
