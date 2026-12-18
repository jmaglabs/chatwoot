# template_category_update: Meta will change the category in 24 hours (correct_category) or has
# already changed it (previous_category). The category sets the price of each message.
class Whatsapp::AccountEvents::TemplateCategory < Whatsapp::AccountEvents::TemplateHandler
  def perform
    return if template_id.blank? || new_category.nil?

    planned_category ? record('template_category_planned', new_category, planned_category) : change_category
  end

  private

  def change_category
    return if previous_category.nil? || !record('template_category_changed', previous_category, new_category)

    known = update_stored_template { |template| template.merge('category' => new_category) }
    sync_templates unless known
  end

  def record(kind, from, to)
    notifier.record(subject: subject(:category), kind: kind, state: "#{kind.delete_prefix('template_category_')}:#{from}:#{to}",
                    data: template_data.merge(from_category: from, to_category: to))
  end

  def new_category
    @new_category ||= code(value[:new_category])
  end

  def previous_category
    @previous_category ||= code(value[:previous_category])
  end

  def planned_category
    @planned_category ||= code(value[:correct_category])
  end
end
