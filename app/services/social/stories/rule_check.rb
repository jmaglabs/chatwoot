# Whether a rule of automatic stories (SocialStoryRule) can work. One that is off may miss its file or its networks, which may have
# been deleted.
class Social::Stories::RuleCheck < ActiveModel::Validator
  def validate(rule)
    @rule = rule
    check_name
    check_times
    check_what if rule.active?
  end

  private

  attr_reader :rule

  def check_name
    add(:name_blank) if rule.name.blank?
    add(:name_long, count: SocialStoryRule::NAME_MAX) if rule.name.to_s.length > SocialStoryRule::NAME_MAX
  end

  def check_times
    add(:no_days) if rule.weekdays.empty? || !rule.weekdays.all?(0..6)
    add(:no_times) if rule.times.empty? || !rule.times.all?(SocialStoryRule::TIME)
    add(:too_many_times, count: SocialStoryRule::MAX_TIMES) if rule.times.size > SocialStoryRule::MAX_TIMES
  end

  def check_what
    return add(:no_network) if rule.inboxes.empty?
    return add(:no_source) unless [rule.file, rule.collection].one?

    rule.file ? check_file : check_collection
  end

  def check_file
    Social::Stories::Fit.new(rule.file, networks).texts.each { |text| rule.errors.add(:base, text) }
  end

  def check_collection
    add(:collection_unfit) unless Social::Stories::PickFile.new(rule).perform
  end

  def networks
    rule.inboxes.map { |inbox| SocialPresenter.network(inbox) }
  end

  def add(reason, **values)
    rule.errors.add(:base, I18n.t("social.stories.errors.#{reason}", **values))
  end
end
