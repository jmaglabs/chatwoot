# What approving a proposal of the Qualificador does (Crm::AiTeam::Decision):
#   qualify:       saves the scores on the leads (Crm::AiTeam::Qualifier::Save)
#   first_contact: sends the template to the leads, by the person who approved
#                  (Crm::AiTeam::Qualifier::FirstContact), once more checking
#                  the template, the leads and the daily limit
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
    proposed = payload['template'].to_h
    template = Crm::AiTeam::Qualifier::Templates.current(account, proposed['inbox_id'], proposed['name'], proposed['language'])
    leads = Array(payload['leads'])
    if template.nil?
      return { 'queued' => 0, 'skipped' => { 'template' => leads.size },
               'notice' => I18n.t('crm_ai_team.qualifier.first_contact.template_gone') }
    end

    result = Crm::AiTeam::Qualifier::FirstContact.new(account).send!(template, leads, sender: user)
    result.merge('notice' => I18n.t('crm_ai_team.qualifier.first_contact.queued', count: result['queued']))
  end
end
