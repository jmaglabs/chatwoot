require 'rails_helper'

RSpec.describe CrmKnowledgeSuggestion do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:suggestion) { create(:crm_knowledge_suggestion, account: account, title: 'Trocas', content: 'Até 30 dias.') }

  it 'becomes a knowledge item, with the edited text, only when approved' do
    item = suggestion.approve!(user: admin, content: 'Até 30 dias, com nota fiscal.')

    expect(item).to have_attributes(title: 'Trocas', content: 'Até 30 dias, com nota fiscal.', source: 'ai_suggestion',
                                    created_by: admin, active: true)
    expect(suggestion.reload).to have_attributes(status: 'approved', knowledge_item: item, reviewed_by: admin)
  end

  it 'keeps a rejected suggestion out of the knowledge base' do
    suggestion.reject!(user: admin)

    expect(suggestion.reload).to have_attributes(status: 'rejected', reviewed_by: admin)
    expect(CrmKnowledgeItem.count).to eq(0)
  end

  it 'cannot be reviewed twice' do
    suggestion.reject!(user: admin)

    expect { suggestion.approve!(user: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(CrmKnowledgeItem.count).to eq(0)
  end

  it 'stays pending when the approved text is invalid' do
    expect { suggestion.approve!(user: admin, title: 'x' * 151) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(suggestion.reload.status).to eq('pending')
  end

  it 'reaches outside the Chat only what goes to the Cérebro' do
    rows = %i[contact_memory company_memory canned_response instruction].index_with do |kind|
      create(:crm_knowledge_suggestion, kind, account: account)
    end
    account_user = create(:user, account: account, role: :agent).account_users.find_by!(account: account)

    expect(described_class.within_reach_of(account_user)).to contain_exactly(suggestion, *rows.values)

    account_user.update!(systems: %w[social])
    expect(described_class.within_reach_of(account_user)).to contain_exactly(suggestion, rows[:company_memory])
  end

  describe 'contact memory suggestions' do
    let(:contact) { create(:contact, account: account) }
    let(:memory_suggestion) { create(:crm_knowledge_suggestion, :contact_memory, account: account, contact: contact) }

    it 'becomes a note of the contact, with the edited text, only when approved' do
      memory = memory_suggestion.approve!(user: admin, content: 'Prefere ligação depois das 18h.')

      expect(memory).to have_attributes(contact: contact, content: 'Prefere ligação depois das 18h.', source: 'ai_suggestion',
                                        created_by: admin)
      expect(memory_suggestion.reload).to have_attributes(status: 'approved', contact_memory: memory)
      expect(CrmKnowledgeItem.count).to eq(0)
    end

    it 'needs a contact of the same account and the note size' do
      foreign = build(:crm_knowledge_suggestion, :contact_memory, account: account, contact: create(:contact))
      long = build(:crm_knowledge_suggestion, :contact_memory, account: account, contact: contact, content: 'x' * 501)

      expect(foreign).not_to be_valid
      expect(long).not_to be_valid
    end

    it 'is deleted with the contact' do
      memory_suggestion
      contact.destroy!

      expect(described_class.count).to eq(0)
    end
  end

  describe 'company memory suggestions' do
    let(:fact) { create(:crm_knowledge_suggestion, :company_memory, account: account) }

    it 'becomes a fact of the company, with the edited text, only when approved' do
      expect { fact }.not_to change(CrmCompanyMemory, :count)

      memory = fact.approve!(user: admin, content: 'Atendemos das 8h às 18h.')

      expect(memory).to have_attributes(account: account, content: 'Atendemos das 8h às 18h.', source: 'ai_suggestion', created_by: admin,
                                        active: true)
      expect(fact.reload).to have_attributes(status: 'approved', company_memory: memory, content: 'Atendemos das 8h às 18h.')
      memory.destroy!
      expect(fact.reload.company_memory_id).to be_nil
    end

    it 'has the size of a fact and stays pending when the memory is full' do
      long = build(:crm_knowledge_suggestion, :company_memory, account: account, content: 'a' * 301)
      expect(long).not_to be_valid

      stub_const('CrmCompanyMemory::MAX_PER_ACCOUNT', 0)
      expect { fact.approve!(user: admin) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(fact.reload).to be_pending
    end
  end

  describe 'instruction suggestions' do
    let(:ai_agent) { create(:crm_ai_agent, account: account, instructions: 'Seja cordial.') }
    let(:instruction) do
      create(:crm_knowledge_suggestion, :instruction, account: account, crm_ai_agent: ai_agent,
                                                      content: 'Peça o número do pedido antes de passar para uma pessoa.')
    end

    it 'adds the text to the agent instructions only when approved' do
      expect(ai_agent.reload.instructions).to eq('Seja cordial.')

      result = instruction.approve!(user: admin)

      expect(result).to eq(ai_agent)
      expect(ai_agent.reload.instructions).to eq("Seja cordial.\n\nPeça o número do pedido antes de passar para uma pessoa.")
      expect(instruction.reload).to have_attributes(status: 'approved', reviewed_by: admin, knowledge_item: nil)
      expect(instruction.reviewed_at).to be_present
      expect(CrmKnowledgeItem.count).to eq(0)
    end

    it 'adds the edited text and keeps it in the history' do
      instruction.approve!(user: admin, title: 'Trocas', content: 'Em trocas, peça o número do pedido.')

      expect(ai_agent.reload.instructions).to eq("Seja cordial.\n\nEm trocas, peça o número do pedido.")
      expect(instruction.reload).to have_attributes(title: 'Trocas', content: 'Em trocas, peça o número do pedido.')
    end

    it 'starts the instructions when the agent has none' do
      ai_agent.update!(instructions: nil)

      instruction.approve!(user: admin)

      expect(ai_agent.reload.instructions).to eq('Peça o número do pedido antes de passar para uma pessoa.')
    end

    it 'refuses text that would pass the instructions limit and changes nothing' do
      ai_agent.update!(instructions: 'x' * (CrmAiAgent::MAX_INSTRUCTIONS - 10))

      expect { instruction.approve!(user: admin) }.to raise_error(ActiveRecord::RecordInvalid) { |error|
        expect(error.record.errors[:content]).to include(I18n.t('crm_knowledge.errors.instructions_full'))
      }
      expect(ai_agent.reload.instructions.length).to eq(CrmAiAgent::MAX_INSTRUCTIONS - 10)
      expect(instruction.reload.status).to eq('pending')
    end

    it 'refuses an edited text that is too long' do
      expect { instruction.approve!(user: admin, content: 'x' * 1_001) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(ai_agent.reload.instructions).to eq('Seja cordial.')
      expect(instruction.reload.status).to eq('pending')
    end

    it 'needs an agent of the same account, a reason and the text size' do
      foreign = build(:crm_knowledge_suggestion, :instruction, account: account, crm_ai_agent: create(:crm_ai_agent))
      missing = build(:crm_knowledge_suggestion, :instruction, account: account, crm_ai_agent: nil)
      no_title = build(:crm_knowledge_suggestion, :instruction, account: account, title: ' ')
      long = build(:crm_knowledge_suggestion, :instruction, account: account, content: 'x' * 1_001)

      expect(foreign).not_to be_valid
      expect(foreign.errors[:crm_ai_agent_id]).to include(I18n.t('crm_knowledge.errors.agent_invalid'))
      expect(missing).not_to be_valid
      expect(no_title).not_to be_valid
      expect(no_title.errors[:title]).to include(I18n.t('crm_knowledge.errors.instruction_title_blank'))
      expect(long).not_to be_valid
      expect(build(:crm_knowledge_suggestion, :instruction, account: account)).to be_valid
    end

    it 'is rejected without touching the agent' do
      instruction.reject!(user: admin)

      expect(instruction.reload).to have_attributes(status: 'rejected', reviewed_by: admin)
      expect(ai_agent.reload.instructions).to eq('Seja cordial.')
      expect { instruction.approve!(user: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it 'is deleted with the agent and listed apart' do
      instruction
      create(:crm_knowledge_suggestion, account: account)

      expect(described_class.instructions).to eq([instruction])
      ai_agent.destroy!
      expect(described_class.instructions.count).to eq(0)
      expect(described_class.count).to eq(1)
    end
  end

  describe 'resposta rápida suggestions' do
    let(:reply) { create(:crm_knowledge_suggestion, :canned_response, account: account, title: '/horario', content: 'Das 9h às 18h.') }

    it 'becomes a resposta rápida of the team, with the edited text, only when approved' do
      expect(reply.title).to eq('horario')
      expect(CannedResponse.count).to eq(0)

      created = reply.approve!(user: admin, title: 'horario_loja', content: 'De segunda a sexta, das 9h às 18h.')

      expect(created).to have_attributes(account_id: account.id, short_code: 'horario_loja', content: 'De segunda a sexta, das 9h às 18h.')
      expect(reply.reload).to have_attributes(status: 'approved', canned_response_id: created.id, title: 'horario_loja',
                                              reviewed_by_id: admin.id)
      expect(described_class.canned_replies).to eq([reply])
    end

    it 'needs a free shortcut of letters, digits, - and _ and the text size' do
      reply
      create(:canned_response, account: account, short_code: 'Horario')

      expect(reply).not_to be_valid
      expect(reply.errors[:title]).to include(I18n.t('crm_knowledge.errors.reply_code_taken', code: 'horario'))
      expect(build(:crm_knowledge_suggestion, :canned_response, account: account, title: 'com espaço')).not_to be_valid
      expect(build(:crm_knowledge_suggestion, :canned_response, account: account, title: 'a' * 31)).not_to be_valid
      expect(build(:crm_knowledge_suggestion, :canned_response, account: account, title: ' ')).not_to be_valid
      expect(build(:crm_knowledge_suggestion, :canned_response, account: account, content: 'a' * 1_001)).not_to be_valid
      expect(build(:crm_knowledge_suggestion, :canned_response, account: create(:account), title: 'horario')).to be_valid
    end

    it 'stays pending when the edited shortcut is taken, and keeps its history once approved' do
      reply
      create(:canned_response, account: account, short_code: 'ocupado')

      expect { reply.approve!(user: admin, title: 'ocupado') }.to raise_error(ActiveRecord::RecordInvalid)
      expect(reply.reload).to have_attributes(status: 'pending', title: 'horario')

      reply.approve!(user: admin)
      expect(reply.reload).to be_valid
    end

    it 'keeps the history when the resposta rápida is deleted' do
      created = reply.approve!(user: admin)
      created.destroy!

      expect(reply.reload).to have_attributes(status: 'approved', canned_response_id: nil, title: 'horario')
    end
  end
end
