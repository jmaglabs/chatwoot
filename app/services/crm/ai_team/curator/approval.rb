# What approving a proposal of the Curador de conhecimento does
# (Crm::AiTeam::Decision): reads now the conversations of the period and inbox
# it proposed, as they are now (the ones read meanwhile are left out). It
# cannot start while another reading runs or with the AI of the account blocked: then it raises Decision::Failed and the
# proposal waits. The answer in the chat gets the progress button
# ({ type: 'learning_run' }) and, at the end, the result (Curator::Report).
module Crm::AiTeam::Curator::Approval
  extend Crm::AiTeam::Curator::Text

  module_function

  def run(activity, user)
    account = activity.account
    check!(account)
    targets = targets(account, activity.payload.to_h)
    fail!('nothing_new') if targets.count.zero?

    run = Crm::Ai::SelfLearningRequest.start!(account, targets, user: user)
    add_progress(activity, run)
    { 'queued' => targets.size, 'run_id' => run.id, 'notice' => t('approval.started', count: targets.size), 'link' => link_to_suggestions }
  rescue Crm::Ai::SelfLearningRequest::Busy
    fail!('running')
  end

  def check!(account)
    fail!('running') if Crm::Ai::SelfLearningRequest.running?(account)
    fail!('blocked') if Crm::Ai::Client.account_blocked_reason(account)
  end

  # Never more conversations than the person approved.
  def targets(account, payload)
    Crm::Ai::SelfLearningTargets.new(account, range: range_of(payload), inbox_id: payload['inbox_id'], limit: payload['count'])
  end

  def range_of(payload)
    return if payload['since'].blank?

    # A period up to "now" (the last 7 days) goes up to now; a closed one (yesterday) keeps its end.
    since = Time.zone.parse(payload['since'])
    payload['exclude_end'] ? since...Time.zone.parse(payload['until'].to_s) : since..Time.current
  end

  def add_progress(activity, run)
    return if activity.thread_id.nil?

    action = { 'type' => 'learning_run', 'run_id' => run.id, 'state' => 'running', 'label' => t('actions.running') }
    CrmAiTeamMessage.where(account_id: activity.account_id, thread_id: activity.thread_id)
                    .where('actions @> ?', [{ activity_id: activity.id }].to_json).find_each do |message|
      message.update!(actions: message.actions + [action])
    end
  end

  def fail!(key, **)
    raise Crm::AiTeam::Decision::Failed, t("approval.failed.#{key}", **)
  end
end
