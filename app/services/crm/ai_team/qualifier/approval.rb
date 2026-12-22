# What approving a proposal of the Qualificador does (Crm::AiTeam::Decision):
#   qualify:       saves the scores on the leads (Crm::AiTeam::Qualifier::Save)
#   first_contact: sends the template to the leads, by the person who approved
#                  (Crm::AiTeam::Qualifier::FirstContact), once more checking
#                  who approved (campaign_manage and a member of the
#                  inbox), the template, the leads and the daily limit
# The result carries the notice the screens show.
module Crm::AiTeam::Qualifier::Approval
  module_function

  def run(activity, user)
    payload = activity.payload.to_h
    payload['action'] == 'first_contact' ? send_contact(activity.account, payload, user) : save(activity.account, payload)
  end

  def save(account, payload)
    result = Crm::AiTeam::Qualifier::Save.new(account).save(payload['leads'])
    result.merge('notice' => I18n.t('crm_ai_team.qualifier.saved', count: result['qualified']))
  end

  def send_contact(account, payload, user)
    leads = Array(payload['leads'])
    account_user = account.account_users.find_by(user_id: user&.id)
    unless Crm::AiTeam::Qualifier::FirstContact.allowed?(account_user)
      return { 'queued' => 0, 'skipped' => { 'not_allowed' => leads.size },
               'notice' => I18n.t('crm_ai_team.qualifier.first_contact.not_allowed') }
    end

    proposed = payload['template'].to_h
    template = Crm::AiTeam::Qualifier::Templates.current(account, account_user, proposed['inbox_id'], proposed['name'],
                                                         proposed['language'])
    if template.nil?
      return { 'queued' => 0, 'skipped' => { 'template' => leads.size },
               'notice' => I18n.t('crm_ai_team.qualifier.first_contact.template_gone') }
    end

    result = Crm::AiTeam::Qualifier::FirstContact.new(account).send!(template, leads, sender: user)
    result.merge('notice' => I18n.t('crm_ai_team.qualifier.first_contact.queued', count: result['queued']))
  end
end
