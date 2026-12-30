# Saves what the AI decided about its own notes of a contact (Crm::Ai::ContactMemoryPrompt#changes). Never touches a
# note of the team. One change that cannot be saved does not stop the others. Without room, the note the AI touched
# the longest ago leaves.
class Crm::Ai::ContactMemoryChanges
  def initialize(conversation, changes)
    @conversation = conversation
    @changes = changes
  end

  def apply!
    # First what leaves, so there is room for what comes.
    @changes.sort_by { |change| change[:op] == 'remove' ? 0 : 1 }.each { |change| save(change) }
  end

  private

  def save(change)
    CrmContactMemory.transaction(requires_new: true) { run(change) }
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.warn("CRM AI contact memory: change not saved in conversation #{@conversation.id}: #{e.class}")
  end

  def run(change)
    case change[:op]
    when 'remove' then notes.written_by_ai.find_by(id: change[:id])&.destroy!
    when 'update' then update(change)
    when 'add' then add(change)
    end
  end

  def update(change)
    note = notes.written_by_ai.find_by(id: change[:id])
    return if note.nil?
    # It became the same as another note: one is enough.
    return note.destroy! if repeated?(change[:note], except: note.id)

    note.update!(content: change[:note], kind: change[:kind] || note.kind, source_conversation: @conversation)
  end

  def add(change)
    return if repeated?(change[:note])

    make_room
    notes.create!(content: change[:note], kind: change[:kind] || CrmContactMemory::KINDS.first, source: 'ai', source_conversation: @conversation)
  end

  def repeated?(content, except: nil)
    text = CrmContactMemory.comparable(content)
    notes.where.not(id: except).pluck(:content).any? { |other| CrmContactMemory.comparable(other) == text }
  end

  def make_room
    extra = notes.written_by_ai.count - CrmContactMemory::MAX_AI_PER_CONTACT + 1
    notes.written_by_ai.order(:updated_at, :id).limit(extra).each(&:destroy!) if extra.positive?
  end

  def notes
    CrmContactMemory.where(account_id: @conversation.account_id, contact_id: @conversation.contact_id)
  end
end
