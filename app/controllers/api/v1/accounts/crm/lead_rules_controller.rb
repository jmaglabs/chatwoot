# Lead rules ("Regras de lead") of the account: administrators only.
class Api::V1::Accounts::Crm::LeadRulesController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_leads
  before_action :authorize_lead_rules
  before_action :fetch_lead_rule, except: [:index, :create]

  def index
    @lead_rules = lead_rules.includes(:inbox, :label, :lead_source, :whatsapp_flow, :funnel, :stage, :target_inbox, :assignee).ordered.to_a
  end

  def show; end

  def create
    @lead_rule = lead_rules.new(lead_rule_params)
    @lead_rule.save!
    render :show, status: :created
  end

  def update
    @lead_rule.update!(lead_rule_params)
    render :show
  end

  def destroy
    @lead_rule.destroy!
    head :ok
  end

  # How many old contacts match the rule and would be marked.
  def existing_contacts
    render json: { count: Crm::Leads::ExistingContacts.new(@lead_rule).count }
  end

  # Marks them, after the administrator saw the count and confirmed.
  def mark_existing_contacts
    Crm::Leads::MarkExistingContactsJob.perform_later(@lead_rule)
    head :accepted
  end

  private

  def lead_rules
    CrmLeadRule.where(account_id: Current.account.id)
  end

  def fetch_lead_rule
    @lead_rule = lead_rules.find(params[:id])
  end

  def authorize_lead_rules
    authorize CrmLeadRule, :"#{action_name}?"
  end

  def lead_rule_params
    params.permit(:name, :active, :condition_type, :inbox_id, :label_id, :lead_source_id, :any_lead_source, :keyword, :whatsapp_flow_id,
                  :funnel_id, :stage_id, :target_inbox_id, :assignee_id)
  end
end
