# Creates a funnel with the stages of one of the starter templates. Stage names
# are stored as data, in Portuguese when the account locale is Portuguese and in
# English otherwise.
class Crm::Funnels::TemplateBuilder
  OPEN_COLORS = %w[#3B82F6 #6366F1 #8B5CF6 #06B6D4 #14B8A6 #D946EF].freeze
  WON_COLOR = '#22C55E'.freeze
  LOST_COLOR = '#64748B'.freeze

  TEMPLATES = {
    'blank' => [
      { pt: 'A fazer', en: 'To do' },
      { pt: 'Em andamento', en: 'In progress' },
      { pt: 'Concluído', en: 'Done', kind: 'won' }
    ],
    'sales' => [
      { pt: 'Novo lead', en: 'New lead' },
      { pt: 'Qualificando', en: 'Qualifying' },
      { pt: 'Proposta enviada', en: 'Proposal sent' },
      { pt: 'Negociação', en: 'Negotiation' },
      { pt: 'Oportunidade ganha', en: 'Deal won', kind: 'won' },
      { pt: 'Oportunidade perdida', en: 'Deal lost', kind: 'lost' }
    ],
    'support' => [
      { pt: 'Novo', en: 'New' },
      { pt: 'Em análise', en: 'Under review' },
      { pt: 'Aguardando cliente', en: 'Waiting on customer' },
      { pt: 'Resolvido', en: 'Resolved', kind: 'won' },
      { pt: 'Cancelado', en: 'Canceled', kind: 'lost' }
    ],
    'recruitment' => [
      { pt: 'Candidatura', en: 'Application' },
      { pt: 'Triagem', en: 'Screening' },
      { pt: 'Entrevista', en: 'Interview' },
      { pt: 'Proposta', en: 'Offer' },
      { pt: 'Contratado', en: 'Hired', kind: 'won' },
      { pt: 'Reprovado', en: 'Rejected', kind: 'lost' }
    ]
  }.freeze

  def self.portuguese?(account)
    account.locale.to_s.start_with?('pt')
  end

  def initialize(account:, name:, description: nil, template: nil)
    @account = account
    @name = name
    @description = description
    @template = template.presence || 'blank'
  end

  def perform
    CrmFunnel.transaction do
      funnel = CrmFunnel.create!(account: @account, name: @name, description: @description, template: @template)
      stage_definitions.each_with_index { |definition, index| create_stage(funnel, definition, index) }
      funnel
    end
  end

  private

  def stage_definitions
    TEMPLATES.fetch(@template, [])
  end

  def create_stage(funnel, definition, index)
    kind = definition[:kind] || 'open'
    funnel.stages.create!(
      account: @account,
      name: self.class.portuguese?(@account) ? definition[:pt] : definition[:en],
      kind: kind,
      color: color_for(kind, index),
      position: index
    )
  end

  def color_for(kind, index)
    return WON_COLOR if kind == 'won'
    return LOST_COLOR if kind == 'lost'

    OPEN_COLORS[index % OPEN_COLORS.size]
  end
end
