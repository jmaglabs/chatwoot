# Which agent of the Equipe de IA a question is for, when the person did not
# pick one ("Automático"): by its words, without an AI call. Anything else
# goes to the Analista, the read-only agent.
module Crm::AiTeam::Router
  RULES = [
    # Creating or adjusting an AI agent of attendance ("Crie um agente para...", "Ajuste o agente Vendas").
    ['builder', /\b(cri[ae]\w*|mont[ae]\w*|ajust\w*|alter\w*|mud[ae]\w*|edit\w*|melhor\w*|configur\w*|deix[ae]\w*|
                    create|build|adjust|change|improve)\b.{0,60}(?<!por\ )(?<!per\ )\bagent(e|es|s)?\b|\bnovo\ agente\b|\bnew\ agent\b/ix],
    ['prospector',
     /prospec|\b(ache|achar|encontr\w*|busc\w*|procur\w*|list\w*)\b.*\b(empresas?|cl[ií]nicas?|lojas?|restaurantes?|neg[oó]cios?|leads? novos?)\b/i],
    ['qualifier', /qualifi[cq]|qualify|enriquec|primeiro contato|first contact|\bnota (do|dos|de) leads?\b|temperatura (do|dos) leads?/i],
    ['supervisor', /\bfila\b|esperando|aguardando|sem resposta|atrasad|distribu|sobrecarreg|\bsla\b/i],
    ['organizer', /duplicad|repetid|incomplet|cadastros?|parad[oa]s?|organiz|limp(ar|eza)|juntar contatos/i],
    ['trainer', /treina|conhecimento|respostas?\ r[aá]pidas?|n[aã]o\ soube|aprender|\bfaq\b|mais\ perguntam|
                 (perguntas?|d[uú]vidas?)\ (mais\ )?(frequentes|comuns)/ix]
  ].freeze
  DEFAULT = 'analyst'.freeze

  module_function

  def pick(text)
    RULES.find { |_kind, pattern| pattern.match?(text.to_s) }&.first || DEFAULT
  end
end
