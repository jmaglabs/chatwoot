# The kind 'canned_response' of CrmKnowledgeSuggestion: a reply the team
# writes again and again, found by the curator. Title is the shortcut
# (without the "/"), content the text; approving creates the resposta
# rápida (CannedResponse) for the whole team.
module CrmKnowledgeSuggestionReply
  extend ActiveSupport::Concern

  MAX_REPLY_CODE = 30
  MAX_REPLY = 1_000
  REPLY_CODE = /\A[[:alnum:]_-]+\z/

  class_methods do
    # A resposta rápida of the account with this shortcut, whatever the case.
    def reply_code_taken?(account, code)
      CannedResponse.where(account_id: account.id).exists?(['LOWER(short_code) = ?', code.to_s.downcase])
    end
  end

  def canned_response_kind?
    kind == 'canned_response'
  end

  private

  # The edited shortcut and text are checked like a new suggestion (and the
  # shortcut against the respostas rápidas of the account) before the reply is created.
  def approve_reply!(user, title, content)
    assign_attributes(title: title.presence || self.title, content: content.presence || self.content)
    raise ActiveRecord::RecordInvalid, self unless valid?

    reply = CannedResponse.create!(account: account, short_code: self.title, content: self.content, created_by: user)
    update!(status: 'approved', reviewed_by: user, reviewed_at: Time.current, canned_response: reply)
    reply
  end

  def reply_text_limits
    reply_code_limits(title.to_s)
    errors.add(:content, reply_error(:reply_blank)) if content.blank?
    errors.add(:content, reply_error(:reply_long, max: MAX_REPLY)) if content.length > MAX_REPLY
  end

  # The shortcut must be free while the suggestion waits (once approved, its reply has it).
  def reply_code_limits(code)
    return errors.add(:title, reply_error(:reply_code_blank)) if code.blank?

    errors.add(:title, reply_error(:reply_code_long, max: MAX_REPLY_CODE)) if code.length > MAX_REPLY_CODE
    errors.add(:title, reply_error(:reply_code_format)) unless REPLY_CODE.match?(code)
    errors.add(:title, reply_error(:reply_code_taken, code: code)) if pending? && code_taken?(code)
  end

  def code_taken?(code)
    account.present? && self.class.reply_code_taken?(account, code)
  end

  def reply_error(key, **)
    self.class.error_text(key, **)
  end
end
