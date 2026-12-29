require_relative 'test_helper'

class CLITest < Minitest::Test
  def test_invalid_arguments
    Dir.mktmpdir do |home|
      [%w[--device], %w[--device backup], %w[get], ['get', ''], %w[get a b], %w[get test/Pictures], %w[ls test/Pictures extra], %w[get test/Pictures extra dest], %w[test cache], %w[test cache clear extra], %w[test clean], %w[test get Pictures], %w[ls], %w[test ls], %w[test get Pictures dest], %w[test cache status], %w[cache clear], %w[cache bad test], %w[--folder test ls]].each do |args|
        _, error, status = Open3.capture3({'STGET_HOME' => home}, CLI, *args)
        assert(!status.success? && error.include?('stget get FOLDER_ID PATH DEST_DIR'), args.inspect)
      end
      assert Dir.empty?(home)
    end
  end

  def test_cache
    Dir.mktmpdir do |home|
      File.write(File.join(home, 'config.json'), JSON.generate(default_device: 'main', devices: [{name: 'main', peer: 'peer'}, {name: 'backup', peer: 'second'}]))
      %w[peer second].each { |id| Dir.mkdir(File.join(home, id)) }
      cache = File.join(home, 'peer', 'test.sqlite3')
      other = File.join(home, 'peer', 'other.sqlite3')
      backup = File.join(home, 'second', 'test.sqlite3')
      File.write(backup, 'backup')
      paths = [cache, cache + '-journal']
      (paths + [other]).each { |path| File.write(path, 'fixture') }
      invoke = lambda do |action, *options|
        out, err, status = Open3.capture3({'STGET_HOME' => home}, CLI, *options, 'cache', action, 'test')
        assert status.success?, err
        out
      end
      _, _, status = Open3.capture3({'STGET_HOME' => home}, CLI, 'cache', 'clear', '../test')
      refute status.success?
      bytes = paths.sum { |path| File.stat(path).blocks * 512 }
      assert invoke.call('status').include?("(#{bytes} bytes)")
      _, error, status = Open3.capture3({'STGET_HOME' => home}, CLI, '--device', 'unknown', 'cache', 'clear', 'test')
      assert !status.success? && error.include?('Unknown device')
      assert invoke.call('clear', '--device', 'backup').include?('cleared index')
      refute File.exist?(backup)
      assert invoke.call('status').include?("(#{bytes} bytes)")
      assert invoke.call('clear').include?('cleared index')
      refute paths.any? { |path| File.exist?(path) }
      assert File.read(other) == 'fixture'
      %w[status clear].each { |action| assert invoke.call(action).include?('0 bytes') }
    end
  end

  def test_devices
    Dir.mktmpdir do |home|
      run = lambda do |*args, success: true|
        out, err, status = Open3.capture3({'STGET_HOME' => home}, CLI, *args)
        assert_equal success, status.success?, "#{args.inspect}: #{err}"
        out.strip
      end
      id = run.call('id')
      run.call('device', 'add', 'main', 'localhost', id)
      run.call('device', 'add', 'backup', '::1', id, '22001')
      config = File.join(home, 'config.json')
      cfg = JSON.parse(File.read(config))
      assert cfg['default_device'] == 'main' && cfg['devices'].none? { |entry| entry.key?('default') }
      File.write(config, JSON.generate(cfg.merge('default_device' => 'missing')))
      run.call('device', 'list', success: false)
      File.write(config, JSON.generate(cfg))
      run.call('device', 'default', 'backup')
      run.call('device', 'default', 'unknown', success: false)
      assert JSON.parse(File.read(config)) == cfg.merge('default_device' => 'backup')
      assert run.call('device', 'list').include?('backup (default)')
      run.call('device', 'remove', 'backup', success: false)
      run.call('device', 'default', 'main')
      listing = run.call('device', 'list')
      assert run.call('device', 'ls') == listing
      expected = <<~TABLE
        NAME            HOST       PORT   DEVICE ID
        main (default)  localhost  22000  #{id}
        backup          ::1        22001  #{id}
      TABLE
      assert listing == expected.strip
      run.call('device', 'add', 'backup', 'other', id, success: false)
      run.call('device', 'add', 'bad', 'other', id[0...-1] + (id.end_with?('A') ? 'B' : 'A'), success: false)
      run.call('device', 'remove', 'main', success: false)
      assert run.call('device', 'list') == listing
      run.call('device', 'remove', 'backup')
      refute run.call('device', 'list').include?('backup')
      assert run.call('id') == id
    end
  end
end
