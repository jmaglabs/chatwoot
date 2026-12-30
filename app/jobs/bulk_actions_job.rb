class BulkActionsJob < ApplicationJob
  include DateRangeHelper

  # A lane of one thread, see config/sidekiq.yml.
  queue_as :bulk_actions
  attr_accessor :records

  MODEL_TYPE = ['Conversation'].freeze

  def perform(account:, params:, user:)
    @account = account
    @user = user
    Current.user = user
    @params = params
    @records = records_to_updated(params[:ids])
    bulk_update
  ensure
    Current.reset
  end

  def bulk_update
    bulk_remove_labels
    bulk_conversation_update
  end

  def bulk_conversation_update
    params = available_params(@params)
    records.each do |conversation|
      bulk_add_labels(conversation)
      fields = allowed_fields(conversation, params)
      bulk_snoozed_until(conversation) if fields.nil? || !params.key?(:status) || fields.key?(:status)
      next unless fields

      leave_to_team(conversation, fields)
      conversation.take_on_opening if fields[:status] == 'open'
      conversation.update(with_opening(conversation, fields))
    end
  end

  # Assigning a conversation that waits for a person is taking it, also for who already had it.
  def with_opening(conversation, fields)
    return fields if fields[:assignee_id].blank? || !Conversations::PendingRule.waiting_to_be_taken?(conversation)

    { status: 'open' }.merge(fields)
  end

  # "Só o atribuído responde": a colleague's conversation keeps its assignee, team and status unless the
  # user may change them in the conversation too (Conversations::ReplyRule). Taking one after the idle time
  # is done in the conversation.
  def allowed_fields(conversation, params)
    return if params.nil?

    refused = Conversations::ReplyRule.new(conversation: conversation, user: @user).refused_fields(params)
    refused << :assignee_id if unreachable_assignee?(conversation, params[:assignee_id])
    params.except(*refused)
  end

  # Only somebody who can open it gets it.
  def unreachable_assignee?(conversation, assignee_id)
    assignee_id.present? && !conversation.inbox.assignable_agent?(assignee_id)
  end

  # A team without the responsible person takes the conversation: it waits in the queue until somebody of the
  # team takes it, like a transfer (Crm::AttendanceHandover).
  def leave_to_team(conversation, fields)
    team = @account.teams.find_by(id: fields[:team_id]) if fields[:team_id].present?
    rule = Conversations::ReplyRule.new(conversation: conversation, user: @user)
    conversation.joins_team_queue = rule.team_takes_away?(team)
  end

  def bulk_remove_labels
    records.each do |conversation|
      remove_labels(conversation)
    end
  end

  def available_params(params)
    return unless params[:fields]

    params[:fields].delete_if { |key, value| value.nil? && key == 'status' }
  end

  def bulk_add_labels(conversation)
    conversation.add_labels(@params[:labels][:add]) if @params[:labels] && @params[:labels][:add]
  end

  def bulk_snoozed_until(conversation)
    conversation.snoozed_until = parse_date_time(@params[:snoozed_until].to_s) if @params[:snoozed_until]
  end

  def remove_labels(conversation)
    return unless @params[:labels] && @params[:labels][:remove]

    labels = conversation.label_list - @params[:labels][:remove]
    conversation.update(label_list: labels)
  end

  def records_to_updated(ids)
    current_model = @params[:type].camelcase
    return unless MODEL_TYPE.include?(current_model)

    scope = current_model.constantize.where(account_id: @account.id, display_id: ids)
    Conversations::PermissionFilterService.new(scope, @user, @account).perform
  end
end
