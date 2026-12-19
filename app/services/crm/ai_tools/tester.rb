# The "Testar" button of a tool (Agente de IA > Ferramentas): one real call with
# what is on the form, saved or not, and example values for the parameters. No AI
# takes part. A saved tool keeps its secret when the form leaves it blank, and only
# for the same server (CrmAiTool asks for it again when the server changes).
#
#   Crm::AiTools::Tester.new(account: account, attributes: { url: ... }, tool: saved_or_nil, arguments: { 'id' => '1' }).perform
#   # => { ok:, status:, http_status:, latency_ms:, content_type:, preview:, missing: }
#
# Raises ActiveRecord::RecordInvalid when the form is not valid, and LimitReached
# after MAX_PER_MINUTE tests of the account in a minute.
class Crm::AiTools::Tester
  class LimitReached < StandardError; end

  MAX_PER_MINUTE = 20
  PREVIEW = 2_000

  def initialize(account:, attributes:, tool: nil, arguments: {})
    @account = account
    @attributes = attributes
    @tool = tool
    @arguments = arguments.to_h
  end

  def perform
    record = form_tool
    raise ActiveRecord::RecordInvalid, record unless record.validate(:tool_test)

    count!
    report(Crm::AiTools::HttpCall.new(record, @arguments).perform)
  end

  private

  # Never saved: the changes live only in this object.
  def form_tool
    record = @tool || CrmAiTool.new(account: @account)
    record.assign_attributes(@attributes)
    record
  end

  def count!
    key = "crm_ai_tools:test:#{@account.id}:#{Time.current.to_i / 60}"
    count = Redis::Alfred.incr(key)
    Redis::Alfred.expire(key, 120) if count == 1
    raise LimitReached if count > MAX_PER_MINUTE
  end

  def report(outcome)
    body = outcome.body.to_s
    { ok: outcome.status == 'ok', status: outcome.status, http_status: outcome.http_status, latency_ms: outcome.latency_ms,
      content_type: outcome.content_type, preview: body.length > PREVIEW ? "#{body.first(PREVIEW)}…" : body.presence,
      missing: outcome.missing }
  end
end
