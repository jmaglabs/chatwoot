# Shared by the contacts and companies lists: page size, stable order and the
# answer for a situation that does not exist.
module SituationListing
  extend ActiveSupport::Concern

  MAX_PER_PAGE = 50

  included do
    rescue_from ActivitySituation::UnknownSituation, with: :render_unknown_situation
  end

  private

  def results_per_page
    return self.class::RESULTS_PER_PAGE if params[:per_page].blank?

    params[:per_page].to_i.clamp(1, MAX_PER_PAGE)
  end

  # Records with the same value (or none) in the sorted column keep their place between pages.
  def sorted(records)
    filtrate(records).order(:id)
  end

  def render_unknown_situation(error)
    render json: { error: error.message }, status: :unprocessable_entity
  end
end
