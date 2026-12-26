require 'rails_helper'

RSpec.describe Crm::Ai::AuditPrompt do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:criteria) do
    CrmAiAuditCriterion.seed_examples!(account)
    CrmAiAuditCriterion.where(account_id: account.id).ordered.to_a
  end
  let(:prompt) { described_class.new(criteria) }
  let(:subject_row) do
    Crm::Ai::AuditSubjects::Subject.new(channel: 'conversation', handled_by: 'ai', lines: ['Customer: Oi', 'AI agent: Olá!'])
  end

  def answer(**extra)
    { scores: { criteria[0].id.to_s => 9, criteria[2].id.to_s => false, '999' => 10 },
      summary: 'Ligue para (11) 91234-5678 ou ana@example.com.', improvement: 'Ofereça o próximo passo.',
      excerpt: 'Olá!' }.merge(extra).to_json
  end

  it 'lists the criteria and asks for a rule only when the AI handled it' do
    text = prompt.system(subject_row)

    expect(text).to include("id #{criteria[0].id}: Cordialidade (0-10, weight 2)", "id #{criteria[2].id}: Resolveu o problema (yes/no, weight 3)")
    expect(text).to include('a general rule in its instructions')
    expect(prompt.system(subject_row.dup.tap { |row| row.handled_by = 'human' })).to include('rule: always null.')
  end

  it 'reads the answer, drops unknown criteria and masks personal data' do
    parsed = prompt.parse("Here it is: #{answer}")

    expect(parsed[:scores]).to eq(criteria[0].id.to_s => 9.0, criteria[2].id.to_s => 0.0)
    expect(parsed[:summary]).to eq('Ligue para *** ou ***.')
    expect(prompt.weighted(parsed[:scores])).to eq(3.6)
  end

  it 'keeps a general rule and drops one with personal data' do
    rule = { 'title' => 'Próximo passo', 'content' => 'Sempre ofereça o próximo passo ao final.' }

    expect(prompt.parse(answer(rule: rule))[:rule]).to eq(title: 'Próximo passo', content: 'Sempre ofereça o próximo passo ao final.')
    expect(prompt.parse(answer(rule: rule.merge('content' => 'Ligue para 11 91234-5678.')))[:rule]).to be_nil
  end

  it 'gives nil for an answer without valid scores' do
    expect(prompt.parse('not json')).to be_nil
    expect(prompt.parse({ scores: { '999' => 5 } }.to_json)).to be_nil
  end

  it 'says why an answer has no score' do
    nothing = criteria.to_h { |criterion| [criterion.id.to_s, nil] }

    expect(prompt.problem({ scores: nothing }.to_json)).to eq(described_class::NOT_APPLICABLE)
    expect(prompt.problem('not json')).to eq('not_json')
    expect(prompt.problem({ scores: {} }.to_json)).to eq('no_scores')
    expect(prompt.problem({ scores: { '999' => 5 } }.to_json)).to eq('other_scores')
  end

  it 'asks for texts shorter than what it keeps' do
    texts = { summary: 's' * described_class::SUMMARY_CHARS, improvement: 'i' * described_class::IMPROVEMENT_CHARS }

    expect(prompt.system(subject_row)).to include('up to 200 characters', 'up to 250 characters', 'up to 150 characters')
    expect(prompt.parse(answer(**texts))).to include(texts)
  end

  it 'adds the instructions of the Auditor before the safety rules' do
    text = described_class.new(criteria, instructions: "## Extra instructions\nSeja rigoroso com o tempo de resposta.").system(subject_row)

    expect(text).to include('Seja rigoroso com o tempo de resposta.')
    expect(text.index('Seja rigoroso')).to be < text.index('Never write names')
    expect(prompt.system(subject_row)).not_to include('Extra instructions')
  end
end
