# Starts a new email thread from the mailbox compose form. Reuses the same
# builders as ConversationsController#create: the first "To" address becomes the
# thread contact (created when unknown) and the first outgoing message carries
# the recipients, subject and attachments. Delivery stays with Chatwoot's
# existing reply mailer.
class Webmail::ComposeService
  MAX_RECIPIENTS = 50
  MAX_SUBJECT_LENGTH = 998

  class InvalidMessage < StandardError
    def initialize(key)
      super(I18n.t("webmail.errors.#{key}"))
    end
  end

  def initialize(access:, inbox:, params:, draft: nil)
    @access = access
    @inbox = inbox
    @params = params
    @draft = draft
  end

  def perform
    validate!
    ActiveRecord::Base.transaction do
      contacts = to_emails.map { |email| find_or_create_contact(email) }
      contact_inbox = ContactInboxBuilder.new(contact: contacts.first, inbox: @inbox, source_id: contacts.first.email).perform
      @conversation = ConversationBuilder.new(params: conversation_params, contact_inbox: contact_inbox).perform
      Messages::MessageBuilder.new(user, @conversation, message_params).perform
      @draft&.destroy!
    end
    @conversation
  end

  def self.parse_emails(value)
    Array(value).flat_map { |item| item.to_s.split(',') }.map(&:strip).compact_blank.uniq(&:downcase)
  end

  private

  def user
    @access.user
  end

  def account
    @access.account
  end

  def to_emails
    @to_emails ||= self.class.parse_emails(@params[:to_emails])
  end

  def cc_emails
    @cc_emails ||= self.class.parse_emails(@params[:cc_emails])
  end

  def bcc_emails
    @bcc_emails ||= self.class.parse_emails(@params[:bcc_emails])
  end

  def subject
    @params[:subject].to_s.strip
  end

  def content
    @params[:content].to_s
  end

  def attachments
    Array(@params[:attachments]).compact_blank
  end

  def validate!
    validate_recipients!
    validate_subject!
    raise InvalidMessage, :missing_content if content.strip.blank? && attachments.empty?
  end

  def validate_recipients!
    lists = [to_emails, cc_emails, bcc_emails]
    raise InvalidMessage, :missing_recipient if to_emails.empty?
    raise InvalidMessage, :too_many_recipients if lists.any? { |list| list.size > MAX_RECIPIENTS }
    raise InvalidMessage, :invalid_email unless lists.flatten.all? { |email| valid_email?(email) }
  end

  def validate_subject!
    raise InvalidMessage, :missing_subject if subject.blank?
    raise InvalidMessage, :subject_too_long if subject.length > MAX_SUBJECT_LENGTH
  end

  def valid_email?(email)
    email.length <= 320 && email.match?(URI::MailTo::EMAIL_REGEXP)
  end

  def find_or_create_contact(email)
    account.contacts.from_email(email) || account.contacts.create!(name: name_from_email(email), email: email)
  end

  def name_from_email(email)
    email.split('@').first.split(/[._+-]+/).compact_blank.map(&:capitalize).join(' ').presence || email
  end

  def conversation_params
    ActionController::Parameters.new(
      additional_attributes: { mail_subject: subject },
      assignee_id: user.id,
      status: 'open'
    )
  end

  def message_params
    ActionController::Parameters.new(
      content: content,
      private: false,
      message_type: 'outgoing',
      subject: subject,
      to_emails: to_emails.join(','),
      cc_emails: cc_emails.join(','),
      bcc_emails: bcc_emails.join(','),
      attachments: attachments
    )
  end
end
