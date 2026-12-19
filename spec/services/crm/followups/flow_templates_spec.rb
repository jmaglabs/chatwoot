require 'rails_helper'

RSpec.describe Crm::Followups::FlowTemplates do
  let(:account) { create(:account) }
  let(:stage) { create(:crm_funnel, :with_stages, account: account).stages.first }

  def step(id, type, fields = {})
    { 'id' => id, 'type' => type }.merge(fields)
  end

  it 'has unique ids and names' do
    expect(described_class.all.map(&:id).uniq.size).to eq(described_class.all.size)
    expect(described_class.all.map { |template| template.name.downcase }.uniq.size).to eq(described_class.all.size)
  end

  it 'has only templates that can be switched on as they are', :aggregate_failures do
    described_class.all.each do |template|
      config = template.trigger_type == 'stage_entered' ? { 'funnel_id' => stage.funnel_id, 'stage_id' => stage.id } : {}
      flow = CrmFollowupFlow.new(template.flow_attributes(config).merge('account' => account))

      expect(flow.active).to be(false)
      flow.active = true
      expect(flow).to be_valid, "#{template.id}: #{flow.errors.full_messages} #{flow.step_errors}"
      expect(template.trigger_type).not_to eq('appointment_no_show')
      expect(template.messages_count).to be_positive
      # The numbers shown do not follow loops.
      expect(flow.steps.to_json).not_to include('"repeat"')
    end
  end

  it 'never hands out the shared design' do
    described_class.find('quiet_customer').flow_attributes['steps'].clear

    expect(described_class.find('quiet_customer').flow_attributes['steps']).not_to be_empty
  end

  it 'counts messages and time on the longest path' do
    template = described_class.new(
      'steps' => [
        step('m1', 'send_message', 'content' => 'a'),
        step('r1', 'classify_reply', 'wait_up_to' => { 'amount' => 1, 'unit' => 'days' },
                                     'branches' => {
                                       'cat_1' => [step('e1', 'end')],
                                       'other' => [step('m2', 'send_message', 'content' => 'b')],
                                       'no_reply' => []
                                     }),
        step('w1', 'wait', 'amount' => 2, 'unit' => 'hours'),
        step('m3', 'send_message', 'content' => 'c'),
        step('w2', 'wait', 'amount' => 9, 'unit' => 'days')
      ]
    )

    expect(template.messages_count).to eq(3)
    expect(template.duration).to eq(26.hours.to_i)
    expect(template).to be_beyond_a_day
  end

  it 'counts the silence before the start in the 24 hours' do
    expect(described_class.find('quiet_customer')).not_to be_beyond_a_day
    expect(described_class.find('win_back')).to be_beyond_a_day
  end

  {
    'Sim, quero seguir' => 'cat_1',
    'quero deixar para depois' => 'cat_2',
    'Ainda não decidi' => 'cat_2',
    'Não quero mais' => 'cat_3',
    'Não vou seguir' => 'cat_3',
    'Prefiro não seguir' => 'cat_3',
    'Quero desistir' => 'cat_3',
    'Quero cancelar' => 'cat_3',
    'Não quero decidir agora' => 'cat_2',
    'Não desisti' => 'cat_1',
    'Nao tenho mais interesse' => 'cat_3',
    'Não' => nil,
    'não vi a proposta' => nil
  }.each do |text, category|
    it "reads \"#{text}\" as #{category || 'other'} in the decision template" do
      reply = described_class.find('decision_pending').flow_attributes['steps'].find { |item| item['type'] == 'classify_reply' }

      expect(Crm::Followups::KeywordClassifier.classify(text, reply['categories'])).to eq(category)
    end
  end
end
