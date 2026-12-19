# Child process of Crm::Knowledge::IsolatedReader: reads one untrusted file and
# writes its text as JSON to the standard output. It has no Rails, no secrets in
# the environment and hard limits of memory and time set by the parent. Never
# write the content of the file anywhere else.
#
#   ruby script/read_knowledge_file.rb <path> <kind>
require 'json'

module Crm; end
module Crm::Knowledge; end

folder = File.expand_path('../app/services/crm/knowledge', __dir__)
%w[file_reader table_lines plain_text pdf_pictures pdf_text office_package docx_text xlsx_text].each { |name| require File.join(folder, name) }

result =
  begin
    Crm::Knowledge::FileReader.read(*ARGV)
  rescue Crm::Knowledge::FileReader::Unreadable => e
    { error: e.code }
  rescue NoMemoryError
    { error: 'too_heavy' }
  rescue StandardError, SystemStackError, NotImplementedError
    { error: 'damaged' }
  end

$stdout.write(JSON.generate(result))
