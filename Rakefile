require "rake/testtask"

# Root holds only the legacy utility library (Basic4.greet / parallel_greet /
# report from the original project) and its CLIs in bin/. The auction
# marketplace is a set of services under services/ + gateway/ + shared/, each
# with its own Rakefile.
Rake::TestTask.new(:test) do |t|
  t.libs << "lib"
  t.libs << "test"
  t.test_files = ["test/test_basic4.rb"]
end

task default: :test
