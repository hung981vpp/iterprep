/// Navigation metadata only. A group label is not an authorization grant.
class AdminSection {
  const AdminSection(this.path, this.title, this.group, this.description);
  final String path, title, group, description;
}
