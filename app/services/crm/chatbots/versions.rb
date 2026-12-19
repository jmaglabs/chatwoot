# Draft and published versions of a chatbot. Editing only changes the draft;
# publishing makes a new version, which new conversations use right away.
class Crm::Chatbots::Versions
  KEEP = 50

  # The flow is not ready: `problems` says why (see Crm::Chatbots::Validator).
  class Invalid < StandardError
    attr_reader :problems

    def initialize(problems)
      @problems = problems
      super(problems.pluck(:message).uniq.join(' '))
    end
  end

  def initialize(chatbot, user: nil)
    @chatbot = chatbot
    @user = user
  end

  def save_draft!(flow)
    problems = validator(flow).shape_errors
    raise Invalid, problems if problems.any?

    @chatbot.update!(draft: flow, draft_saved_at: Time.current, draft_saved_by: @user)
  end

  def discard_draft!
    @chatbot.update!(draft: nil, draft_saved_at: nil, draft_saved_by: nil)
  end

  # Publishes what is on the editor. Nothing new: keeps the current version.
  def publish!
    @chatbot.with_lock do
      flow = @chatbot.current_flow
      problems = validator(flow).errors
      raise Invalid, problems if problems.any?
      next if @chatbot.draft.nil? && @chatbot.published_version_id

      version = @chatbot.versions.create!(number: @chatbot.versions.maximum(:number).to_i + 1, flow: flow, user: @user)
      @chatbot.update!(published_version: version, draft: nil, draft_saved_at: nil, draft_saved_by: nil)
      prune
    end
    @chatbot
  end

  # An old version comes back as the draft: the administrator looks at it and publishes.
  def restore!(version)
    save_draft!(version.flow)
  end

  private

  def validator(flow)
    Crm::Chatbots::Validator.new(flow, account: @chatbot.account, chatbot: @chatbot)
  end

  # The versions that conversations in progress still use stay.
  def prune
    old = @chatbot.versions.newest_first.offset(KEEP).ids - @chatbot.runs.active.distinct.pluck(:version_id)
    @chatbot.versions.where(id: old).delete_all if old.any?
  end
end
