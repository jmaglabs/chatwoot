# Keeps what the person wrote as a draft, for its time, or sends it now. Nothing is kept when a network would not take it.
#
#   Social::SavePublication.new(publication, inboxes).perform(params) # params[:send] => 'draft', 'schedule' or 'now'
class Social::SavePublication
  class Refused < StandardError; end

  DRAFT = 'draft'.freeze
  SCHEDULE = 'schedule'.freeze
  NOW = 'now'.freeze
  MAX_AHEAD = 1.year
  FIELDS = { 'post' => %i[caption link image_format], 'story' => %i[image_format mentions] }.freeze

  # inboxes: the ones the person may post to.
  pattr_initialize :publication, :inboxes

  def perform(params)
    publication.transaction do
      publication.lock! if publication.persisted?
      refuse(:already_sent) unless publication.editable?

      write(params)
      schedule(params[:scheduled_at]) if params[:send] == SCHEDULE
      Social::Publishing::Start.new(publication).now if params[:send] == NOW
    end
  end

  private

  def write(params)
    publication.update!(**params.slice(*FIELDS[publication.kind]).to_h.symbolize_keys, status: SocialPublication::DRAFT, scheduled_at: nil)
    replace_files(Array(params[:file_ids]).map(&:to_i).uniq)
    replace_targets(Array(params[:inbox_ids]).map(&:to_i).uniq)
    publication.reload
  end

  # The lock keeps them in the library meanwhile (SocialMediaFile#keep_for_pending_publications).
  def replace_files(ids)
    refuse(:too_many_files, count: SocialPublication::MAX_FILES) if ids.size > SocialPublication::MAX_FILES

    found = publication.account.social_media_files.where(id: ids).order(:id).lock.pluck(:id)
    refuse(:file_gone) if found.size < ids.size

    publication.publication_files.delete_all
    ids.each_with_index { |id, position| publication.publication_files.create!(file_id: id, position: position) }
  end

  def replace_targets(ids)
    chosen = inboxes.where(id: ids).order(:id).to_a
    refuse(:inbox_gone) if chosen.size < ids.size

    publication.targets.delete_all
    chosen.each { |inbox| publication.targets.create!(inbox: inbox) }
  end

  # As the person typed it, in the timezone of the account: "2026-12-30T14:30".
  def schedule(text)
    Date.parse(text.to_s) # refuses February 31, which would become March 3
    time = SocialPresenter.timezone(publication.account).parse(text.to_s)
    refuse(:time_missing) if time.nil?
    refuse(:time_past) if time.past?
    refuse(:time_far) if time > MAX_AHEAD.from_now

    publication.assign_attributes(status: SocialPublication::SCHEDULED, scheduled_at: time)
    publication.save!(context: :sending)
  rescue ArgumentError
    refuse(:time_missing)
  end

  def refuse(reason, **values)
    raise Refused, I18n.t("social.publications.errors.#{reason}", **values)
  end
end
