namespace :lucid do
  namespace :backoffice do
    desc "Delete activity events older than config.activity_retention"
    task purge: :environment do
      puts "removed #{Lucid::Backoffice::Activity::Purge.call} activity events"
    end

    desc "List configuration problems of the back office (names that do not exist, missing indexes and partials)"
    task check: :environment do
      problems = Lucid::Backoffice::Diagnostics.check
      if problems.empty?
        puts "No configuration problems"
      else
        problems.each { |problem| puts Lucid::Backoffice::Diagnostics.format(problem) }
        exit(1)
      end
    end
  end
end
