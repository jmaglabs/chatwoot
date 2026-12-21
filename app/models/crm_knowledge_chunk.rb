# A piece of the text of a knowledge base file (Crm::Knowledge::Chunker).
class CrmKnowledgeChunk < ApplicationRecord
  belongs_to :account
  belongs_to :crm_knowledge_file

  # Accents and punctuation out, so "Preço:" and "preco" are the same word. The
  # question goes through the same cleaning in Crm::Knowledge::Excerpts.
  ACCENTS = 'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑáàâãäéèêëíìîïóòôõöúùûüçñ'.freeze
  PLAIN = 'aaaaaeeeeiiiiooooouuuucnaaaaaeeeeiiiiooooouuuucn'.freeze
  LANGUAGE = 'portuguese'.freeze

  # Fills the search words; a word of the file name is worth more.
  def self.index_words(file)
    where(crm_knowledge_file_id: file.id).update_all([<<~SQL.squish, { language: LANGUAGE, name: file.name }]) # rubocop:disable Rails/SkipsModelValidations
      search = setweight(to_tsvector(:language, #{words_sql(':name')}), 'B') ||
               setweight(to_tsvector(:language, #{words_sql("coalesce(heading, '') || ' ' || content")}), 'C')
    SQL
  end

  def self.words_sql(text)
    "regexp_replace(lower(translate(#{text}, '#{ACCENTS}', '#{PLAIN}')), '[^a-z0-9]+', ' ', 'g')"
  end
  private_class_method :words_sql
end
