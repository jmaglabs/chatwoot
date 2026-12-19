# What each block of a flow needs to work (see Crm::Chatbots::Validator).
module Crm::Chatbots::BlockValidation
  ERROR_TEXT_MAX = 1000
  ATTEMPTS = (1..10)
  TIMEOUT_MINUTES = (1..(30 * 24 * 60))
  RULES = (1..10)
  ACTIONS = (1..10)

  private

  def check_block(block)
    send(:"check_#{block['type']}", block)
    add(block['id'], :exit_missing) unless exits(block).all? { |id| by_id.key?(id) }
  end

  def exits(block)
    return [] if block['type'] == 'menu' && !objects?(block['options'])

    Crm::Chatbots::Flow.exits(block)
  end

  def check_message(block)
    check_text(block, block['text'], required: true)
  end

  def check_menu(block)
    check_text(block, block['text'], required: true)
    check_options(block)
    check_retries(block)
  end

  def check_options(block)
    titles = objects?(block['options']) ? block['options'].pluck('title') : []
    return add(block['id'], :options_count, max: Crm::Chatbots::Choices::MAX) unless titles.size.between?(1, Crm::Chatbots::Choices::MAX)

    max = Crm::Chatbots::Choices::TITLE_MAX
    plain = titles.map { |title| Crm::Followups::KeywordClassifier.normalize(title) }
    return add(block['id'], :option_title, max: max) unless titles.all? { |title| text?(title, max) }

    add(block['id'], :option_repeated) if plain.compact_blank.uniq.size < plain.size
  end

  def check_question(block)
    check_text(block, block['text'], required: true)
    check_retries(block)
    return add(block['id'], :answer_type) unless Crm::Chatbots::Answer::TYPES.include?(block['answer_type'])

    check_field(block, block['save_to'], block['answer_type']) if block['save_to'].present?
  end

  def check_retries(block)
    check_text(block, block['error_text'], max: ERROR_TEXT_MAX)
    add(block['id'], :attempts, max: ATTEMPTS.max) unless optional?(block['max_attempts'], ATTEMPTS)
    add(block['id'], :timeout) unless optional?(block['timeout_minutes'], TIMEOUT_MINUTES)
  end

  def optional?(value, range)
    value.nil? || (value.is_a?(Integer) && range.cover?(value))
  end

  def check_condition(block)
    rules = block['rules']
    valid = objects?(rules) && RULES.cover?(rules.size) && %w[all any].include?(block['match'])
    return add(block['id'], :rules, max: RULES.max) unless valid

    rules.each { |rule| check_rule(block, rule) }
  end

  def check_action(block)
    actions = block['actions']
    return add(block['id'], :actions, max: ACTIONS.max) unless objects?(actions) && ACTIONS.cover?(actions.size)

    actions.each { |action| check_one_action(block, action) }
  end

  def check_one_action(block, action)
    case action['type']
    when 'add_label', 'remove_label' then check_label(block, action['label'])
    when 'set_field' then check_set_field(block, action)
    when 'move_stage' then check_stage(block, action)
    when 'set_team' then check_set_team(block, action)
    when 'start_followup' then check_followup(block, action)
    else add(block['id'], :action)
    end
  end

  def check_wait(block)
    duration = Crm::Chatbots::Flow.wait_duration(block)
    add(block['id'], :wait) unless duration && duration <= Crm::Chatbots::Flow::MAX_WAIT
  end

  def check_chatbot(block)
    add(block['id'], :chatbot) unless block['chatbot_id'].is_a?(Integer) && CrmChatbot.exists?(id: block['chatbot_id'], account_id: @account.id)
  end

  def check_ai(block)
    check_text(block, block['text'])
  end

  def check_team(block)
    check_text(block, block['text'])
    add(block['id'], :team) unless block['team_id'].nil? || Team.exists?(id: block['team_id'], account_id: @account.id)
    add(block['id'], :agent) unless block['user_id'].nil? || AccountUser.exists?(user_id: block['user_id'], account_id: @account.id)
  end

  def check_end(block)
    check_text(block, block['text'])
  end
end
