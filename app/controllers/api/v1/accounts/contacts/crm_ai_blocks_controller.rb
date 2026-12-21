# "Bloquear IA" of one contact (CrmContactAiBlock): the AI never answers this
# person, in any inbox. Every member who talks to the customer can turn it on
# and off; each change goes to the audit log.
class Api::V1::Accounts::Contacts::CrmAiBlocksController < Api::V1::Accounts::Contacts::BaseController
  before_action { authorize CrmContactAiBlock }

  def show
    @block = find_block
  end

  # Idempotent: 201 when blocked now, 200 when it was already blocked.
  def create
    @block = CrmContactAiBlock.block!(@contact, created_by: Current.user)
    blocked = @block.previously_new_record?
    audit('ai_block') if blocked
    render :show, status: blocked ? :created : :ok
  end

  def destroy
    audit('ai_unblock') if CrmContactAiBlock.unblock!(@contact)
    @block = nil
    render :show
  end

  private

  def find_block
    CrmContactAiBlock.includes(:created_by).find_by(account_id: Current.account.id, contact_id: @contact.id)
  end

  def audit(action)
    AuditLogs::Recorder.contact_ai_block(@contact, Current.user, request.remote_ip, action: action)
  end

  # Who talks to the customer must be able to keep the AI away from them.
  def required_permission
    :show?
  end
end
