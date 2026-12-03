u = User.find_by_username("root")
raise "no root user" unless u
u.update!(password: ENV.fetch("BOOTSTRAP_ROOT_PASSWORD", "Studenttrack!2026"),
          password_confirmation: ENV.fetch("BOOTSTRAP_ROOT_PASSWORD", "Studenttrack!2026"))
puts "PASSWORD_SET"

ns = u.namespace
p = Project.find_by_full_path("root/diary")
unless p
  p = Projects::CreateService.new(
    u,
    name: "diary",
    path: "diary",
    namespace_id: ns.id,
    visibility_level: 0
  ).execute
end
raise "project create failed: #{p.errors.full_messages}" unless p.persisted?
puts "PROJECT_ID=#{p.id}"

t = u.personal_access_tokens.active.find_by(name: "bootstrap")
unless t
  t = u.personal_access_tokens.create!(
    name: "bootstrap",
    scopes: ["api", "read_repository", "write_repository"],
    expires_at: 365.days.from_now
  )
end
puts "TOKEN=#{t.token}"
