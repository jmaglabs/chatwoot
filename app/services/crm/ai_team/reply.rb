# What an agent of the Equipe de IA answers: the text (Markdown), the buttons
# it offers (see Crm::AiTeam::Actions) and how the call went.
#   status: ok, error (the AI call failed) or blocked (the AI of the account
#   is off, has no key or reached its monthly limit).
Crm::AiTeam::Reply = Struct.new(:content, :actions, :status, :error_code, :activity_kind, :activity_status, :payload,
                                keyword_init: true) do
  def initialize(**)
    super
    self.actions ||= []
    self.status ||= 'ok'
    self.payload ||= {}
  end

  def ok?
    status == 'ok'
  end
end
