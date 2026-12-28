# Puts a publication on its way to its networks. Under the lock of the row, so it starts only once.
class Social::Publishing::Start
  pattr_initialize :publication

  # Raises ActiveRecord::RecordInvalid when a network would not take it (Social::PublicationRules).
  def now
    publication.with_lock do
      next unless publication.draft? || publication.scheduled?

      publication.scheduled_at = nil
      send_targets(publication.targets, context: :sending)
    end
  end

  def due
    late = false
    publication.with_lock do
      next unless publication.scheduled? && publication.scheduled_at.past?

      late = publication.scheduled_at < SocialPublication::LATE_AFTER.ago
      late ? refuse('late') : send_targets(publication.targets)
    end
    Social::Publishing::Settle.new(publication).perform if late || publication.targets.empty?
  end

  # Only what surely did not go out, or the one the person looked for on the network and did not find.
  def again(target_id: nil)
    publication.with_lock do
      next unless publication.failed?

      targets = target_id ? publication.targets.unconfirmed.where(id: target_id) : publication.targets.failed
      send_targets(targets, context: :sending) if targets.any?
    end
  end

  private

  def send_targets(targets, context: nil)
    targets = targets.to_a
    publication.status = SocialPublication::PUBLISHING
    publication.save!(context: context)
    targets.each do |target|
      target.update!(**SocialPublicationTarget::FROM_THE_START, status: SocialPublicationTarget::PUBLISHING, next_attempt_at: Time.current,
                                                                error_kind: nil, error_detail: nil)
      Social::PublishTargetJob.perform_later(target)
    end
  end

  def refuse(kind)
    publication.publishing!
    publication.targets.each { |target| target.finish!(SocialPublicationTarget::FAILED, error_kind: kind) }
  end
end
