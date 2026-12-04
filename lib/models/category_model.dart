class Category {
  final String id;
  final String name;
  final String? parentId; // null = main category
  final String? image;

  Category({required this.id, required this.name, this.parentId, this.image});
}
