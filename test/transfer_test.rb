require_relative 'test_helper'
require_relative '../lib/bep'
require_relative '../lib/transfer'
require_relative '../lib/index'

class TransferTest < Minitest::Test
  include BEP
  include Index
  include Transfer

  def block_data(*)
    @payload
  end

  def test_inflate
    assert_equal 'abcabcabc', inflate([9].pack('N') + "\x32abc\x03\x00".b)
  end

  def test_transfer
    Dir.mktmpdir { |root| check_transfer(root) }
  end

  def check_transfer(root)
    @destination = root
    @home = root
    @peer = 'peer'
    @folder = 'test'
    Dir.mkdir(File.join(root, @peer))
    check_migration
    @selection = 'Pictures/A'
    @index_id = (1 << 64) - 1
    @payload = 'first'
    records = ['Pictures/A', 'Pictures/B'].flat_map do |path|
      [encode(1 => path, 2 => 1), file(path)]
    end
    update(encode(1 => @folder, 2 => records, 3 => 4), true)
    assert @db.get_first_value("SELECT count(*) FROM files WHERE typeof(parent) != 'text' OR typeof(name) != 'text'").zero?
    @command = 'ls'
    @selection = ''.b
    assert selected_entries.empty? # fixture has no explicit Pictures entry
    @selection = 'Pictures'
    assert selected_entries.keys.sort == %w[Pictures/A Pictures/B]
    @selection = 'Pictures/A'
    assert selected_entries.keys.sort == %w[Pictures/A Pictures/A/file]
    check_completion(root)
    refute File.exist?(root + '/Pictures')
    @command = 'get'
    transfer(selected_entries)
    refute File.exist?(root + '/B')
    @selection = 'Pictures/B'
    transfer(selected_entries)
    @payload = 'second'
    update(encode(1 => @folder, 2 => file(@selection), 3 => 5, 4 => 4), false)
    transfer(selected_entries)
    assert File.read(root + '/A/file') == 'first'
    target = root + '/B/file'
    assert File.read(target) == 'second'
    File.write(target, 'local')
    transfer(selected_entries)
    assert File.read(target) == 'second'
    @selection = 'Pictures/B/file'
    @destination = root + '/single/'
    transfer(selected_entries)
    assert_equal 'second', File.read(root + '/single/file')
    @destination = root + '/single'
    transfer(selected_entries)
    @destination = root + '/renamed'
    transfer(selected_entries)
    assert_equal 'second', File.read(@destination)
    @contents = true
    assert_raises(RuntimeError) { transfer(selected_entries) }
    @selection = 'Pictures/B'
    @destination = root + '/contents'
    transfer(selected_entries)
    assert_equal 'second', File.read(@destination + '/file')
    @destination += '/'
    transfer(selected_entries)
    refute File.exist?(@destination + 'B')
    @contents = false
    transfer(selected_entries)
    assert_equal 'second', File.read(@destination + 'B/file')
    assert Dir.glob(root + '/**/*.files*').empty?
    check_updates
  ensure
    @db&.close
  end

  def check_migration
    db = SQLite3::Database.new(cache_path)
    db.execute('CREATE TABLE files (parent BLOB, name BLOB, kind INTEGER, body BLOB, PRIMARY KEY(parent, name)) WITHOUT ROWID')
    db.execute('INSERT INTO files VALUES (?, ?, 1, ?)', ['Café'.b, '旅行'.b, 'data'.b])
    db.close
    open_database(cache_path)
    @command = 'ls'
    @selection = 'Café'.b
    assert selected_entries.keys == ['Café/旅行'.b]
    assert @db.get_first_row('SELECT typeof(parent), typeof(name), typeof(body) FROM files') == %w[text text blob]
  end

  def check_updates
    @selection = 'Pictures/B'
    deleted = encode(1 => 'Pictures/B/file', 6 => 1)
    # A bad record must roll back both the preceding delete and the checkpoint.
    assert_raises(KeyError) do
      update(encode(1 => @folder, 2 => [deleted, ''.b], 3 => 6, 4 => 5), false)
    end
    assert selected_entries.key?('Pictures/B/file')
    assert_equal 5, @db.get_first_value('SELECT sequence FROM checkpoint')
    update(encode(1 => @folder, 2 => [deleted, file('Pictures/B2')], 3 => 6, 4 => 5), false)
    assert selected_entries.keys == ['Pictures/B']
    update(encode(1 => @folder, 2 => file('New'), 3 => 1), true)
    assert selected_entries.empty?
  end

  def check_completion(home)
    cfg = {default_device: 'main', devices: [{name: 'main', peer: 'peer'}]}
    File.write(File.join(home, 'config.json'), JSON.generate(cfg))
    @db.close
    open_database(cache_path)
    assert @index_id == (1 << 64) - 1 && @sequence == 4
    complete = lambda do |*args|
      out, err, status = Open3.capture3({'STGET_HOME' => home}, CLI, '__complete', *args)
      assert status.success?, err
      out.lines.map(&:chomp)
    end
    assert complete.call('--device', 'ma') == ['main']
    assert complete.call('ls', 'test/Pictures/') == %w[test/Pictures/A/ test/Pictures/B/]
    assert complete.call('get', 'test', 'Pictures/A/f') == ['Pictures/A/file']
    assert complete.call('ls', 'test', 'Pictures/A/f').empty?
  end

  def file(path)
    block = encode(2 => @payload.size, 3 => Digest::SHA256.digest(@payload))
    encode(1 => path + '/file', 3 => @payload.size, 16 => block)
  end
end
