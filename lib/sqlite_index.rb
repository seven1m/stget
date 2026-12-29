require 'sqlite3'
require 'zlib'

module SQLiteIndex
  def open_database(path)
    @db = SQLite3::Database.new(path)
    unless @db.get_first_value('PRAGMA user_version') == 1
      initialize_schema
    end
    # Syncthing index IDs are unsigned and can exceed SQLite's signed int64.
    id, @sequence = @db.get_first_row('SELECT id, sequence FROM checkpoint') || ['0', 0]
    @index_id = Integer(id)
  end

  def initialize_schema
    raise 'Unsupported index version' unless @db.get_first_value('PRAGMA user_version').zero?
    migrate = @db.table_info('files').any? { |column| column['type'].casecmp?('BLOB') && column['name'] == 'parent' }
    @db.transaction do
      @db.execute('ALTER TABLE files RENAME TO old_files') if migrate
      @db.execute_batch(<<~SQL)
        PRAGMA page_size = 4096;
        CREATE TABLE IF NOT EXISTS files (
          parent TEXT, name TEXT, kind INTEGER, body BLOB,
          PRIMARY KEY(parent, name)
        ) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS checkpoint (id TEXT, sequence INTEGER);
        PRAGMA user_version = 1;
      SQL
      if migrate
        @db.execute('INSERT INTO files SELECT CAST(parent AS TEXT), CAST(name AS TEXT), kind, body FROM old_files')
        @db.execute('DROP TABLE old_files')
      end
    end
    @db.execute('VACUUM') if migrate
  end

  def reset_database
    @db.execute('DELETE FROM files')
    @db.execute('DELETE FROM checkpoint')
  end

  def update(body, full)
    batch = decode(body, [2])
    raise 'Unexpected folder' unless batch[1] == @folder
    @db.transaction do
      reset_database if full
      raise 'Missing index batch' unless batch.fetch(4, 0) == (full ? 0 : @sequence)
      @db.prepare('INSERT OR REPLACE INTO files VALUES (?, ?, ?, ?)') do |insert|
        batch[2].each do |raw|
          info = decode(raw)
          parent, _, name = info.fetch(1).force_encoding(Encoding::UTF_8).rpartition('/')
          if info[6] == 1 || info[7] == 1
            @db.execute('DELETE FROM files WHERE parent = ? AND name = ?', [parent, name])
          else
            # The primary key already holds the path. Keep the remaining
            # protobuf fields, including the original block hashes.
            if raw.getbyte(0) == 10
              length, start = number(raw, 1)
              raw = raw.byteslice(start + length..-1)
            end
            insert.execute!([parent, name, info.fetch(2, 0), Zlib::Deflate.deflate(raw, 1)])
          end
        end
      end
      @db.execute('DELETE FROM checkpoint')
      @db.execute('INSERT INTO checkpoint VALUES (?, ?)', [@index_id.to_s, batch.fetch(3, 0)])
    end
    @sequence = batch.fetch(3, 0)
    warn "Index #{@sequence}/#{@maximum}" if ENV['SYNC_DEBUG']
  end

  def selected_entries
    entries = {}
    selection = @selection.dup.force_encoding(Encoding::UTF_8)
    parent, _, name = selection.rpartition('/')
    listing = @command == 'ls'
    fields = listing ? 'parent, name, kind' : 'parent, name, kind, body'
    query = "SELECT #{fields} FROM files WHERE parent = ? AND name = ?"
    params = [parent, name]
    if listing
      query += ' UNION ALL SELECT ' + fields + ' FROM files WHERE parent = ?'
      params << selection
    else
      query += ' UNION ALL SELECT ' + fields + ' FROM files WHERE parent = ? OR (parent >= ? AND parent < ?)'
      # In binary order, all descendants fall between path/ and path0.
      params.push(selection, selection + '/', selection + '0')
    end
    @db.execute(query, params) do |dir, base, kind, body|
      path = dir.empty? ? base : dir + '/' + base
      entries[path.b] = listing ? {2 => kind} : decode(Zlib::Inflate.inflate(body), [16]).merge(1 => path)
    end
    entries
  end
end
