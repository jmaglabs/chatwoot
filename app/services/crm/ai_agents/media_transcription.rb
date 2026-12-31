# The words of one audio or video of the customer: transcribed once and kept with
# the message, where the people of the inbox read them too (part of Crm::AiAgents::Media).
class Crm::AiAgents::MediaTranscription
  LOCK_TIME = 3.minutes
  WAIT_SECONDS = 60

  # nil when the file was not transcribed; blank when nobody speaks in it.
  def self.text(attachment)
    attachment.meta.to_h[Crm::AiAgents::Media::TRANSCRIPT]
  end

  # run: Crm::AiAgents::RunRecorder.
  def initialize(agent:, conversation:, run:)
    @agent = agent
    @conversation = conversation
    @run = run
  end

  # True when a file was transcribed now: time passed since the turn began.
  def done?
    @done.present?
  end

  # nil when the attachment has its words now, or the failed Crm::Ai::Result.
  # The block gives the Crm::Ai::AudioFile and is only asked when it is needed.
  # busy: the code of Crm::Ai::MediaError when another answer never finished with the file.
  # Two messages in a row may need the same file at the same time: one transcribes, the other waits.
  def call(attachment, busy:)
    WAIT_SECONDS.times do
      return if heard?(attachment)

      failure = nil
      held = Redis::LockManager.new.with_lock("crm_ai_audio:#{attachment.id}", LOCK_TIME) do
        failure = transcribe(attachment, yield) unless heard?(attachment)
      end
      return failure if held

      sleep(1)
    end
    raise Crm::Ai::MediaError, busy
  end

  private

  def heard?(attachment)
    !self.class.text(attachment.reload).nil?
  end

  def transcribe(attachment, file)
    result = Crm::Ai::Transcriber.new(account: @conversation.account, agent: @agent, conversation: @conversation).call(file)
    @run.audio(@agent, result)
    return result unless result.ok?

    @done = true
    keep(attachment, result.content)
  end

  # The text shows up with the file in the conversation.
  def keep(attachment, text)
    attachment.update_column(:meta, attachment.meta.to_h.merge(Crm::AiAgents::Media::TRANSCRIPT => text)) # rubocop:disable Rails/SkipsModelValidations
    Message.find(attachment.message_id).send_update_event
    nil
  end
end
