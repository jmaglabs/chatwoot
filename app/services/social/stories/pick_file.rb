# The next file of a rule of automatic stories. From a collection, one that was never a story, in no order; then the one that was a
# story the longest ago. nil when there is none that the networks take.
class Social::Stories::PickFile
  pattr_initialize :rule

  def perform
    return rule.file if rule.collection.nil?

    networks = rule.inboxes.map { |inbox| SocialPresenter.network(inbox) }
    candidates.find { |file| Social::Stories::Fit.new(file, networks).problems.empty? }
  end

  private

  def candidates
    used = SocialPublicationFile.joins(:publication).merge(rule.account.social_publications.story)
                                .group(:file_id).select(:file_id, 'MAX(social_publications.created_at) AS used_at')
    rule.collection.files.joins("LEFT JOIN (#{used.to_sql}) uses ON uses.file_id = social_media_files.id")
        .order(Arel.sql('uses.used_at ASC NULLS FIRST, RANDOM()'))
  end
end
