# Which agent of the Equipe de IA a question is for, when the person did not
# pick one ("Automático"): by its words, without an AI call. Anything else
# goes to the Analista, the read-only agent.
module Crm::AiTeam::Router
  RULES = [
    # The general agent: the plan of the month and who does what.
    ['coordinator', /\bagente geral\b|\bgeneral agent\b|\bplano (do|deste|para o) m[eê]s\b|\bbater a meta\b|\bplan (for )?th(e|is) month\b|
                     \bdistribu\w* (as )?tarefas\b/ix],
    # Creating or adjusting an AI agent of attendance: "agente de IA/de atendimento", "Crie um agente...", "novo agente".
    # Never a question about the people who attend ("Qual o melhor agente da semana?" goes to the Analista).
    ['builder', /\b(cri[ae]\w*|mont[ae]\w*|ajust\w*|alter\w*|mud[ae]\w*|edit\w*|melhor\w*|configur\w*|deix[ae]\w*|
                    create|build|adjust|change|improve)\b.{0,60}\b(agentes?\ (de\ )?(ia|atendimento)|ai\ agents?)\b|
                 \b(cri[ae]\w*|mont[ae]\w*|create|build)\b.{0,40}\b(um|an?)\ agente?\b|
                 \bnovo\ agente\b|\bnew\ agent\b|\bcriador\ de\ agentes\b|\bagent\ builder\b/ix],
    ['prospector',
     /prospec|\b(ache|achar|encontr\w*|busc\w*|procur\w*|list\w*)\b.*\b(empresas?|cl[ií]nicas?|lojas?|restaurantes?|neg[oó]cios?|leads? novos?)\b/i],
    ['qualifier', /qualifi[cq]|qualify|enriquec|primeiro contato|first contact|\bnota (do|dos|de) leads?\b|temperatura (do|dos) leads?/i],
    ['supervisor', /\bfila\b|esperando|aguardando|sem resposta|atrasad|distribu|sobrecarreg|\bsla\b/i],
    ['organizer', /duplicad|repetid|incomplet|cadastros?|parad[oa]s?|organiz|limp(ar|eza)|juntar contatos/i],
    # Reading conversations to learn (Curador de conhecimento): "analise as conversas recentes",
    # "aprenda com as conversas desta semana", "leia as conversas da caixa Vendas", "curador".
    ['curator', /\bcurador|\bcurator\b|(?<![[:alpha:]])(aprend[[:alpha:]]*|ler|leia|l[eê]|estud[[:alpha:]]*|learn|read)\s
                 (com\s|das\s|nas\s|from\s|the\s)?.{0,20}\bconversas?\b|an[aá]lis[[:alpha:]]*\s+(as\s+)?conversas\s+recentes|
                 novos?\s+conhecimentos?|\banaly[sz]e\s+(the\s+)?recent\s+conversations\b/ix],
    ['trainer', /treina|conhecimento|respostas?\ r[aá]pidas?|n[aã]o\ soube|aprender|\bfaq\b|mais\ perguntam|
                 (perguntas?|d[uú]vidas?)\ (mais\ )?(frequentes|comuns)/ix]
  ].freeze
  DEFAULT = 'analyst'.freeze

  module_function

  def pick(text)
    RULES.find { |_kind, pattern| pattern.match?(text.to_s) }&.first || DEFAULT
  end
end
