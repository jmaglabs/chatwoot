# An action on a comment that is not possible, said before asking Instagram. The message is ready for the team.
class Instagram::Comments::Refused < StandardError
  attr_reader :reason, :conversation

  def initialize(reason, conversation: nil, message: nil)
    @reason = reason
    @conversation = conversation
    super(message || I18n.t("instagram_comments.errors.#{reason}"))
  end
end
