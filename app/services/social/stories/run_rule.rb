# Sends the stories of a rule whose time came. Under the lock of the rule, and with one row for each time (SocialStorySlot), so the
# same one never goes out twice.
class Social::Stories::RunRule
  # Older than this, it is not sent any more: the next one is coming.
  LATE_AFTER = 1.hour
  LOOK_BACK = 1.day

  pattr_initialize :rule

  def perform
    failed = []
    rule.with_lock do
      next unless rule.active?

      now = Time.current
      times = rule.times_between([rule.checked_at, LOOK_BACK.ago].max, now)
      rule.update_columns(checked_at: now) # rubocop:disable Rails/SkipsModelValidations
      failed = times.filter_map { |time| slot_at(time) }.each { |slot| in_their_language { run(slot) } }.select(&:error_kind)
    end
    failed.each { |slot| warn_administrators(slot) }
  end

  private

  # Why it was refused is kept as text, for "Histórico" and the e-mail.
  def in_their_language(&)
    I18n.with_locale(rule.account.locale, &)
  end

  # nil when somebody already took it.
  def slot_at(time)
    row = { rule_id: rule.id, runs_at: time, created_at: Time.current }
    id = SocialStorySlot.insert(row, unique_by: %i[rule_id runs_at]).rows.flatten.first # rubocop:disable Rails/SkipsModelValidations
    rule.slots.find(id) if id
  end

  def run(slot)
    return slot.update!(error_kind: 'late') if slot.runs_at < LATE_AFTER.ago

    file = Social::Stories::PickFile.new(rule).perform
    return slot.update!(error_kind: rule.collection ? 'collection_empty' : 'no_file') if file.nil?

    slot.update!(publication: send_story(file))
  rescue ActiveRecord::RecordInvalid => e
    slot.update!(error_kind: 'refused', error_detail: e.record.errors.map(&:message).uniq.join(' '))
  end

  # All or nothing: a refused one leaves nothing behind.
  def send_story(file)
    rule.transaction(requires_new: true) do
      story = rule.publications.create!(account: rule.account, created_by: rule.created_by, kind: SocialPublication::STORY,
                                        request_id: SecureRandom.uuid, image_format: rule.image_format, mentions: rule.mentions)
      story.publication_files.create!(file: file, position: 0)
      rule.inboxes.each { |inbox| story.targets.create!(inbox: inbox) }
      Social::Publishing::Start.new(story.reload).now
      story
    end
  end

  # Once, and not again while it goes on for the same reason.
  def warn_administrators(slot)
    before = rule.slots.where(runs_at: ...slot.runs_at).order(:runs_at).last
    return if before&.error_kind == slot.error_kind

    AdministratorNotifications::SocialMailer.with(account: rule.account).story_rule_failed(slot).deliver_later
  end
end
