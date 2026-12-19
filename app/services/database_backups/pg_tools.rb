# pg_dump and pg_restore for the database copies, with the connection of the app.
# Runs the programs without a shell and keeps the password out of the arguments.
require 'open3'

module DatabaseBackups::PgTools
  class Error < StandardError; end

  module_function

  # Writes a custom-format dump of the app database to path.
  def dump(path)
    run!('pg_dump', '--format=custom', '--no-password', "--file=#{path}")
  end

  # Checks the copy the way a restore reads it, without a database: the table of contents
  # and then every entry. Returns the number of tables with data.
  def verify(path)
    listing = run!('pg_restore', '--list', path.to_s)
    run!('pg_restore', '--file=/dev/null', path.to_s)
    tables = listing.lines.count { |line| line.match?(/\d+; \d+ \d+ TABLE DATA /) }
    raise Error, 'A cópia não tem dados de tabelas.' if tables.zero?

    tables
  end

  def run!(*command)
    stdout, stderr, status = Open3.capture3(connection_env, *command)
    raise Error, "#{command.first} falhou: #{clean(stderr)}" unless status.success?

    stdout
  rescue Errno::ENOENT
    raise Error, "#{command.first} não está instalado neste servidor."
  end

  def connection_env
    config = ActiveRecord::Base.connection_db_config.configuration_hash
    {
      'PGHOST' => config[:host].to_s,
      'PGPORT' => config[:port].to_s,
      'PGUSER' => config[:username].to_s,
      'PGPASSWORD' => config[:password].to_s,
      'PGDATABASE' => config[:database].to_s
    }.reject { |_key, value| value.empty? }
  end

  def clean(text)
    text.to_s.gsub(/password[^\s]*/i, 'password=[FILTRADO]').squish.truncate(300)
  end
end
