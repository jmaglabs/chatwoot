# message_template_quality_update: the quality score went up or down. Only a drop is e-mailed.
class Whatsapp::AccountEvents::TemplateQuality < Whatsapp::AccountEvents::TemplateHandler
  RANKS = { 'RED' => 1, 'YELLOW' => 2, 'GREEN' => 3 }.freeze

  def perform
    return if score.nil? || template_id.blank?

    current = notifier.record(subject: subject(:quality), kind: kind, state: score, active: %w[RED YELLOW].include?(score), email: dropped?,
                              data: template_data.merge(from_quality: previous_score, to_quality: score))
    return unless current

    known = update_stored_template { |template| template.merge('quality_score' => { 'score' => score }) }
    sync_templates unless known
  end

  private

  def score
    @score ||= code(value[:new_quality_score])
  end

  def previous_score
    @previous_score ||= code(value[:previous_quality_score]) || 'UNKNOWN'
  end

  def kind
    dropped? ? 'template_quality_dropped' : 'template_quality'
  end

  # From "not rated yet", only a low score is a drop.
  def dropped?
    return false unless RANKS.key?(score)

    RANKS[score] < RANKS.fetch(previous_score, RANKS['YELLOW'])
  end
end
