# What an agent of the Equipe de IA answers: the text (Markdown), the buttons
# it offers and how the call went.
#   status: ok, error (the AI call failed) or blocked (the AI of the account
#   is off, has no key or reached its monthly limit).
#   actions: link (opens a screen), schedule (every day at a time), list (the
#   items of a proposal), approve and reject (a proposal; the Central adds the
#   activity_id of the log).
#   payload / result: what the log keeps of the proposal and of what was done.
#   activity: the log row, when the agent already created it (to count it under a lock).
Crm::AiTeam::Reply = Struct.new(:content, :actions, :status, :error_code, :activity_kind, :activity_status, :payload, :result,
                                :activity, keyword_init: true) do
  def initialize(**)
    super
    self.actions ||= []
    self.status ||= 'ok'
    self.payload ||= {}
    self.result ||= {}
  end

  def ok?
    status == 'ok'
  end
end
