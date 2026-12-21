require 'rails_helper'

RSpec.describe Crm::Followups::StepsValidator do
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }

  def errors_for(steps)
    described_class.new(steps, account_id: account.id).errors
  end

  def error_keys_for(steps)
    errors_for(steps).map { |error| [error[:step_id], error[:message]] }
  end

  def message(key, **)
    I18n.t("crm_followups.errors.steps.#{key}", **)
  end

  def wait(id, amount = 1, unit = 'hours')
    { 'id' => id, 'type' => 'wait', 'amount' => amount, 'unit' => unit }
  end

  def send_message(id, content = 'Oi {{contact.first_name}}')
    { 'id' => id, 'type' => 'send_message', 'content' => content }
  end

  def classify(id, categories: nil, branches: nil, mode: 'keywords')
    {
      'id' => id, 'type' => 'classify_reply', 'mode' => mode, 'wait_up_to' => { 'amount' => 2, 'unit' => 'days' },
      'categories' => categories || [{ 'key' => 'yes', 'label' => 'Sim', 'keywords' => %w[sim quero] }],
      'branches' => branches || { 'yes' => [], 'other' => [], 'no_reply' => [] }
    }
  end

  it 'accepts a complete valid tree' do
    team = create(:team, account: account)
    steps = [
      wait('w1', 2, 'days'),
      send_message('m1', 'Olá {{contact.name}}, aqui é {{ agent.name }} da {{inbox.name}}'),
      { 'id' => 'c1', 'type' => 'condition', 'rule' => 'has_label', 'label' => 'vip',
        'yes' => [{ 'id' => 'a1', 'type' => 'action', 'kind' => 'assign', 'team_id' => team.id }],
        'no' => [{ 'id' => 'a2', 'type' => 'action', 'kind' => 'move_stage', 'funnel_id' => funnel.id,
                   'stage_id' => funnel.stages.second.id }] },
      classify('r1', branches: { 'yes' => [{ 'id' => 'a3', 'type' => 'action', 'kind' => 'add_label', 'label' => 'quente' }],
                                 'other' => [{ 'id' => 'a4', 'type' => 'action', 'kind' => 'open_case', 'title' => 'Ligar' }],
                                 'no_reply' => [{ 'id' => 'rp', 'type' => 'repeat', 'target_step_id' => 'm1', 'max_times' => 3 }] }),
      { 'id' => 'e1', 'type' => 'end' }
    ]

    expect(errors_for(steps)).to eq([])
  end

  it 'requires a list of objects' do
    expect(error_keys_for('nope')).to eq([[nil, message(:steps_not_list)]])
    expect(error_keys_for(['x'])).to eq([[nil, message(:step_not_object)]])
  end

  it 'limits the number of steps to 50' do
    steps = (1..51).map { |n| wait("w#{n}") }

    expect(error_keys_for(steps)).to include([nil, message(:too_many_steps, max: 50)])
    expect(errors_for(steps.first(50))).to eq([])
  end

  it 'limits nesting to 5 levels' do
    build = lambda do |level|
      return [wait("w#{level}")] if level > 6

      [{ 'id' => "c#{level}", 'type' => 'condition', 'rule' => 'replied', 'yes' => build.call(level + 1), 'no' => [] }]
    end

    expect(error_keys_for(build.call(1))).to include([nil, message(:too_deep, max: 5)])
  end

  it 'requires unique valid ids' do
    expect(error_keys_for([wait('a b')])).to include([nil, message(:id_invalid)])
    expect(error_keys_for([wait('w1'), wait('w1')])).to include(['w1', message(:id_duplicated, id: 'w1')])
  end

  it 'rejects unknown types and steps after end' do
    expect(error_keys_for([{ 'id' => 'x', 'type' => 'jump' }])).to eq([['x', message(:type_invalid)]])
    expect(error_keys_for([{ 'id' => 'e', 'type' => 'end' }, wait('w')])).to eq([['e', message(:end_not_last)]])
  end

  it 'checks the waits' do
    expect(error_keys_for([wait('w', 0)])).to eq([['w', message(:wait_amount, max: 999)]])
    expect(error_keys_for([wait('w', 1, 'weeks')])).to eq([['w', message(:wait_unit)]])
    expect(error_keys_for([wait('w', 91, 'days')])).to eq([['w', message(:wait_too_long)]])
    expect(errors_for([wait('w', '30', 'minutes')])).to eq([])
  end

  it 'checks message content and variables' do
    expect(error_keys_for([send_message('m', ' ')])).to eq([['m', message(:content_blank)]])
    expect(error_keys_for([send_message('m', 'a' * 4001)])).to eq([['m', message(:content_too_long, max: 4000)]])
    expect(error_keys_for([send_message('m', 'Oi {{contact.email}}')])).to eq([['m', message(:unknown_variable, name: 'contact.email')]])
  end

  it 'checks conditions' do
    condition = { 'id' => 'c', 'type' => 'condition', 'yes' => [], 'no' => [] }

    expect(error_keys_for([condition.merge('rule' => 'weather')])).to eq([['c', message(:rule_invalid)]])
    expect(error_keys_for([condition.merge('rule' => 'has_label', 'label' => 'bad label')])).to eq([['c', message(:label_invalid)]])
    expect(error_keys_for([condition.merge('rule' => 'conversation_status', 'status' => 'closed')])).to eq([['c', message(:status_invalid)]])
    expect(error_keys_for([condition.merge('rule' => 'replied', 'yes' => nil)])).to eq([['c', message(:branch_invalid)]])
    expect(errors_for([condition.merge('rule' => 'conversation_status', 'status' => 'pending')])).to eq([])
  end

  it 'only accepts funnels and stages of the account' do
    other_funnel = create(:crm_funnel, :with_stages)
    condition = { 'id' => 'c', 'type' => 'condition', 'rule' => 'in_stage', 'yes' => [], 'no' => [] }

    expect(errors_for([condition.merge('funnel_id' => funnel.id, 'stage_id' => funnel.stages.first.id)])).to eq([])
    expect(error_keys_for([condition.merge('funnel_id' => other_funnel.id, 'stage_id' => other_funnel.stages.first.id)]))
      .to eq([['c', message(:stage_invalid)]])
    expect(error_keys_for([condition.merge('funnel_id' => funnel.id, 'stage_id' => other_funnel.stages.first.id)]))
      .to eq([['c', message(:stage_invalid)]])
  end

  it 'checks reply classification' do
    expect(error_keys_for([classify('r', mode: 'magic')])).to include(['r', message(:mode_invalid)])
    expect(error_keys_for([classify('r', categories: [])])).to include(['r', message(:categories_blank)])
    expect(error_keys_for([classify('r', categories: [{ 'key' => 'other', 'label' => 'X', 'keywords' => ['x'] }])]))
      .to include(['r', message(:category_key_invalid)])
    expect(error_keys_for([classify('r', categories: [{ 'key' => 'yes', 'label' => 'Sim', 'keywords' => [] }])]))
      .to include(['r', message(:keywords_blank, label: 'Sim')])
    expect(error_keys_for([classify('r', branches: { 'maybe' => [] })])).to include(['r', message(:reply_branch_unknown, key: 'maybe')])
    duplicated = [{ 'key' => 'a', 'label' => 'A', 'keywords' => ['a'] }, { 'key' => 'a', 'label' => 'B', 'keywords' => ['b'] }]
    expect(error_keys_for([classify('r', categories: duplicated, branches: {})])).to include(['r', message(:category_key_duplicated, key: 'a')])
  end

  it 'accepts the ai mode without keywords' do
    step = classify('r', mode: 'ai', categories: [{ 'key' => 'price', 'label' => 'Preço' }], branches: { 'price' => [] })

    expect(errors_for([step])).to eq([])
  end

  it 'checks actions' do
    other_user = create(:user)
    agent = create(:user, account: account, role: :agent)
    action = { 'id' => 'a', 'type' => 'action' }

    expect(error_keys_for([action.merge('kind' => 'explode')])).to eq([['a', message(:action_kind_invalid)]])
    # Only macros resolve conversations (user, 21/12/2026).
    expect(error_keys_for([action.merge('kind' => 'resolve')])).to eq([['a', message(:action_kind_invalid)]])
    expect(error_keys_for([action.merge('kind' => 'assign')])).to eq([['a', message(:assign_target)]])
    expect(error_keys_for([action.merge('kind' => 'assign', 'user_id' => other_user.id)])).to eq([['a', message(:assign_user_invalid)]])
    expect(error_keys_for([action.merge('kind' => 'assign', 'team_id' => create(:team).id)])).to eq([['a', message(:assign_team_invalid)]])
    expect(error_keys_for([action.merge('kind' => 'handoff_alert', 'title' => '')])).to eq([['a', message(:alert_title, max: 160)]])
    expect(errors_for([action.merge('kind' => 'assign', 'user_id' => agent.id)])).to eq([])
  end

  it 'accepts the alert step and the old "open a case" step, which runs as an alert' do
    action = { 'id' => 'a', 'type' => 'action' }

    expect(errors_for([action.merge('kind' => 'handoff_alert', 'title' => 'Ligar')])).to eq([])
    expect(errors_for([action.merge('kind' => 'open_case', 'title' => 'Ligar')])).to eq([])
    expect(error_keys_for([action.merge('kind' => 'open_case', 'title' => '')])).to eq([['a', message(:alert_title, max: 160)]])
  end

  it 'only lets repeat go back to an earlier step of its own path or of the paths above' do
    nested = { 'id' => 'c', 'type' => 'condition', 'rule' => 'replied',
               'yes' => [send_message('m2'), { 'id' => 'r', 'type' => 'repeat', 'target_step_id' => 'w1', 'max_times' => 2 }],
               'no' => [send_message('m3')] }
    expect(errors_for([wait('w1'), nested])).to eq([])

    jump_sideways = nested.merge('yes' => [{ 'id' => 'r', 'type' => 'repeat', 'target_step_id' => 'm3', 'max_times' => 2 }])
    expect(error_keys_for([wait('w1'), jump_sideways])).to eq([['r', message(:repeat_target)]])

    forward = [{ 'id' => 'r', 'type' => 'repeat', 'target_step_id' => 'w1', 'max_times' => 2 }, wait('w1')]
    expect(error_keys_for(forward)).to eq([['r', message(:repeat_target)]])

    too_many = [wait('w1'), { 'id' => 'r', 'type' => 'repeat', 'target_step_id' => 'w1', 'max_times' => 11 }]
    expect(error_keys_for(too_many)).to eq([['r', message(:repeat_max, min: 1, max: 10)]])
  end

  it 'speaks Portuguese' do
    I18n.with_locale(:pt_BR) do
      expect(errors_for([send_message('m', '')]).first[:message]).to eq('Escreva a mensagem.')
    end
  end
end
