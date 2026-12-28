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

  it 'accepts a complete valid flow' do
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

  it 'requires unique valid ids' do
    expect(error_keys_for([wait('a b')])).to include([nil, message(:id_invalid)])
    expect(error_keys_for([wait('w1'), wait('w1')])).to include(['w1', message(:id_duplicated, id: 'w1')])
  end

  it 'rejects unknown types' do
    expect(error_keys_for([{ 'id' => 'x', 'type' => 'jump' }])).to eq([['x', message(:type_invalid)]])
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

  describe 'links' do
    let(:first) { wait('w1').merge('next' => 'm1') }
    let(:message_step) { send_message('m1').merge('next' => nil) }

    def linked(*blocks, start: 'w1', active: false)
      steps = { 'start' => start, 'blocks' => blocks }
      described_class.new(steps, account_id: account.id, active: active).errors.map { |error| [error[:step_id], error[:message]] }
    end

    def condition(on_yes, on_no)
      { 'id' => 'c1', 'type' => 'condition', 'rule' => 'replied', 'yes' => on_yes, 'no' => on_no }
    end

    it 'accepts paths that meet again and exits that end the flow' do
      expect(linked(first, message_step.merge('next' => 'c1'), condition('w2', nil), wait('w2'))).to eq([])
      expect(linked(first.merge('next' => 'c1'), condition('m1', 'm2'), message_step, send_message('m2').merge('next' => 'm1'))).to eq([])
    end

    it 'refuses a link that closes a loop, on the step that goes back' do
      loop_message = message(:loop)

      expect(linked(first, message_step.merge('next' => 'w1'))).to eq([['m1', loop_message]])
      expect(linked(first.merge('next' => 'w1'))).to eq([['w1', loop_message]])
      expect(linked(first, message_step.merge('next' => 'c1'), condition(nil, 'w1'))).to eq([['c1', loop_message]])
      # Also between steps the start does not lead to.
      expect(linked(first.merge('next' => nil), message_step.merge('next' => 'w2'), wait('w2').merge('next' => 'm1')))
        .to eq([['w2', loop_message]])
    end

    it 'refuses a loop closed by the way out of a repeat, which has no limit' do
      again = { 'id' => 'r1', 'type' => 'repeat', 'target_step_id' => 'w1', 'max_times' => 2 }

      expect(linked(first, message_step.merge('next' => 'r1'), again.merge('next' => nil))).to eq([])
      expect(linked(first, message_step.merge('next' => 'r1'), again.merge('next' => 'm1'))).to eq([['r1', message(:loop)]])
    end

    it 'only lets repeat go back to a step that leads to it' do
      again = { 'id' => 'r1', 'type' => 'repeat', 'max_times' => 2, 'next' => 'm2' }
      blocks = lambda do |target|
        [first.merge('next' => 'c1'), condition('m1', 'm3'), message_step.merge('next' => 'r1'), send_message('m3'),
         again.merge('target_step_id' => target), send_message('m2')]
      end

      %w[w1 c1 m1].each { |target| expect(linked(*blocks.call(target))).to eq([]) }
      ['m2', 'm3', 'r1', 'gone', nil].each { |target| expect(linked(*blocks.call(target))).to eq([['r1', message(:repeat_target)]]) }
    end

    it 'refuses links to steps that do not exist and broken places on the board' do
      expect(linked(first)).to eq([['w1', message(:link_unknown)]])
      expect(linked(message_step)).to eq([[nil, message(:start_unknown)]])
      expect(linked(first.merge('next' => { 'id' => 'm1' }), message_step)).to eq([['w1', message(:link_unknown)]])
      expect(linked(first, message_step.merge('position' => { 'x' => 10.5, 'y' => -20 }))).to eq([])
      expect(linked(first, message_step.merge('position' => { 'x' => 'a', 'y' => 1 }))).to eq([['m1', message(:position_invalid)]])
    end

    it 'only accepts steps out of the way while the flow is off' do
      expect(linked(first, message_step, wait('w9'))).to eq([])
      expect(linked(first, message_step, wait('w9'), active: true)).to eq([['w9', message(:not_linked)]])
    end
  end

  it 'speaks Portuguese' do
    I18n.with_locale(:pt_BR) do
      expect(errors_for([send_message('m', '')]).first[:message]).to eq('Escreva a mensagem.')
    end
  end
end
