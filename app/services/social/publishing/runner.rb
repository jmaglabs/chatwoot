# Takes a post to one network, a step at a time, and leaves the next one scheduled: nobody waits here for the network to work on a video.
#
# It never publishes twice: only who holds the lock of the target works on it, SENDING is written down before the call that
# publishes, and whoever finds the target there (a lost answer, a restart) asks the network what happened instead of repeating it.
class Social::Publishing::Runner
  class LostLock < StandardError; end

  LOCK_FOR = 5.minutes
  CHECK_AGAIN = 30.seconds
  PROCESSING_LIMIT = 30.minutes
  # What each network raises when a call fails.
  REFUSALS = [Instagram::GraphClient::Error, GoogleBusiness::Error].freeze
  RETRIES = [1.minute, 5.minutes, 15.minutes].freeze

  pattr_initialize :target

  def perform
    advance if take
  rescue LostLock
    Rails.logger.warn("[Social] target #{target.id} is with someone else")
  rescue *REFUSALS => e
    fail_with(Social::Publishing::Failure.from(e))
  rescue Social::Publishing::Failure => e
    fail_with(e)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: target.publication.account).capture_exception
    fail_with(Social::Publishing::Failure.new('unknown', e.class.name))
  end

  # Writes down how far it went, and renews the lock.
  def keep(**attributes)
    mine { target.update!(locked_until: LOCK_FOR.from_now, **attributes) }
  end

  private

  def take
    target.with_lock do
      next false unless target.publishing? && !target.locked_until&.future? && !target.next_attempt_at&.future?

      @token = SecureRandom.uuid
      target.update!(lock_token: @token, locked_until: LOCK_FOR.from_now)
    end
  end

  def mine
    target.with_lock do
      raise LostLock unless target.publishing? && target.lock_token == @token

      yield
    end
  end

  def advance
    case target.step
    when SocialPublicationTarget::SENDING then check_sent
    when SocialPublicationTarget::CONFIRMING then confirm
    else hand_over
    end
  end

  def hand_over
    raise Social::Publishing::Failure, 'module_off' unless allowed?

    go_to(SocialPublicationTarget::PROCESSING) if target.step.nil?
    network.prepare
    return publish if network.ready?
    raise Social::Publishing::Failure, 'slow' if target.step_at < PROCESSING_LIMIT.ago

    again(CHECK_AGAIN)
  end

  def publish
    go_to(SocialPublicationTarget::SENDING)
    sent(call_network)
  end

  # nil when the answer was lost.
  def call_network
    publish_there
  rescue *REFUSALS => e
    return if Social::Publishing::Failure.uncertain?(e)

    go_to(SocialPublicationTarget::PROCESSING)
    raise
  end

  # From here on a refusal proves nothing, since the network also refuses what is already out: the step stays SENDING, and
  # it ends with the post found there or with the person looking for it.
  def check_sent
    found = network.find_sent
    raise Social::Publishing::Failure, 'unconfirmed' if !found && target.attempts >= RETRIES.size

    sent(found || publish_there)
  end

  def publish_there
    network.publish || raise(Instagram::GraphClient::Error, :no_answer)
  end

  def sent(external_id)
    return again(RETRIES.first) if external_id.nil?

    known = { external_id: (external_id if external_id.is_a?(String)) }
    return finish(SocialPublicationTarget::PUBLISHED, **known, published_at: Time.current) unless network.confirms?

    go_to(SocialPublicationTarget::CONFIRMING, **known)
    again(network.check_again)
  end

  def confirm
    return finish(SocialPublicationTarget::PUBLISHED, published_at: Time.current) if network.confirmed?

    wait_for_confirmation
  rescue *REFUSALS => e
    wait_for_confirmation(e.detail)
  end

  def wait_for_confirmation(detail = nil)
    return again(network.check_again) if target.step_at > PROCESSING_LIMIT.ago

    finish(SocialPublicationTarget::UNCONFIRMED, error_kind: 'unconfirmed', error_detail: detail)
  end

  def fail_with(failure)
    unsure = target.step == SocialPublicationTarget::SENDING
    if (unsure || failure.transient?) && target.attempts < RETRIES.size
      return again(RETRIES[target.attempts], attempts: target.attempts + 1, error_detail: failure.detail)
    end

    finish(unsure ? SocialPublicationTarget::UNCONFIRMED : SocialPublicationTarget::FAILED,
           error_kind: unsure ? 'unconfirmed' : failure.kind, error_detail: failure.detail)
  rescue LostLock
    Rails.logger.warn("[Social] target #{target.id} is with someone else")
  end

  def go_to(step, **attributes)
    keep(step: step, step_at: Time.current, **attributes)
  end

  def again(wait, **attributes)
    time = wait.from_now
    mine { target.update!(next_attempt_at: time, lock_token: nil, locked_until: nil, **attributes) }
    Social::PublishTargetJob.set(wait_until: time).perform_later(target)
  end

  def finish(status, **attributes)
    attributes = { error_kind: nil, error_detail: nil, **attributes }
    mine { target.finish!(status, attributes) }
    Social::Publishing::Settle.new(target.publication).perform
    Social::Publishing::ReadBack.new(target).perform if target.published?
  end

  def allowed?
    account = target.publication.account
    account.active? && (target.google? || AccountModules.enabled?(account, "channel_#{target.network}"))
  end

  def network
    @network ||= network_class.new(target, self)
  end

  def network_class
    return Social::Publishing::Google if target.google?
    return target.instagram? ? Social::Publishing::InstagramStory : Social::Publishing::FacebookStory if target.publication.story?

    target.instagram? ? Social::Publishing::Instagram : Social::Publishing::Facebook
  end
end
