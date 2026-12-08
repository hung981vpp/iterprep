// Preview fixtures, not a published competency framework.
const careerTechnologies = <String, List<String>>{
  'Backend Developer': ['Python', 'Node.js', 'Java'],
  'Frontend Developer': ['React', 'Vue', 'Angular'],
  'Fullstack Developer': ['React / Node.js', 'React / Python'],
  'Mobile Developer': ['Flutter', 'React Native'],
  'QA / Tester': ['Manual Testing', 'Automation Testing'],
};

List<String> previewSkillsForRole(String role) => switch (role) {
  'Backend Developer' => [
    'HTTP & REST API',
    'SQL',
    'Lập trình hướng đối tượng',
  ],
  'Frontend Developer' => ['HTML & CSS', 'JavaScript', 'Web accessibility'],
  'Fullstack Developer' => ['JavaScript', 'HTTP & REST API', 'SQL'],
  'Mobile Developer' => [
    'Quản lý trạng thái',
    'Vòng đời ứng dụng',
    'HTTP & REST API',
  ],
  _ => ['Thiết kế kiểm thử', 'Báo cáo lỗi', 'Kiểm thử API'],
};
