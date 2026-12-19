# The ready-made follow-ups of config/crm_followup_templates.yml. The browser
# only sends which template (and stage) it wants, never the design of the flow.
class Crm::Followups::FlowTemplates
  FILE = Rails.root.join('config/crm_followup_templates.yml')
  FLOW_FIELDS = %w[name description trigger_type trigger_config steps].freeze
  DAY = 24.hours

  class << self
    def all
      @all ||= YAML.safe_load_file(FILE).map { |data| new(data.deep_dup) }
    end

    # nil when there is no such template.
    def find(id)
      all.find { |template| template.id == id.to_s }
    end
  end

  def initialize(data)
    @data = data
  end

  def id
    @data['id']
  end

  def name
    @data['name']
  end

  def description
    @data['description']
  end

  def trigger_type
    @data['trigger_type']
  end

  # Attributes of a new flow; `trigger_config` completes the one of the template.
  def flow_attributes(trigger_config = {})
    attributes = @data.slice(*FLOW_FIELDS).deep_dup
    attributes.merge('trigger_config' => (attributes['trigger_config'] || {}).merge(trigger_config), 'active' => false)
  end

  # Most messages a customer can get.
  def messages_count
    paths.map { |path| path.count { |step| message?(step) } }.max.to_i
  end

  # Seconds between the start and the last message, on the longest path.
  def duration
    paths.map { |path| seconds_until_last_message(path) }.max.to_i
  end

  # Some message may go out more than a day after the customer last wrote.
  def beyond_a_day?
    silence = (@data.dig('trigger_config', 'silence_hours') || 0).hours
    silence + duration > DAY
  end

  private

  def paths
    @paths ||= paths_of(@data['steps'])
  end

  # Every way through a list of steps, as flat lists (templates use no `repeat`).
  def paths_of(steps)
    steps.reduce([[]]) do |found, step|
      found.flat_map { |path| ended?(path) ? [path] : ways_through(step).map { |way| path + way } }
    end
  end

  def ways_through(step)
    branches = Crm::Followups::StepTree.children(step)
    return [[step]] if branches.empty?

    branches.flat_map { |_key, steps| paths_of(steps).map { |path| [step, *path] } }
  end

  def ended?(path)
    path.last.present? && path.last['type'] == 'end'
  end

  def message?(step)
    step['type'] == 'send_message'
  end

  def seconds_until_last_message(path)
    last = path.rindex { |step| message?(step) }
    last ? path.first(last).sum { |step| seconds_waiting(step) } : 0
  end

  def seconds_waiting(step)
    Crm::Followups::StepsValidator.wait_duration(step['wait_up_to'] || step).to_i
  end
end
