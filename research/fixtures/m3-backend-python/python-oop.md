# Python OOP — trạng thái instance

Tài liệu thử nghiệm M3 cho Backend Python/Fresher. Nội dung tự biên soạn, cần review trước phát hành học tập.

Class gom trạng thái và hành vi. Thuộc tính instance lưu trạng thái riêng của từng object. Thuộc tính class có thể được chia sẻ; đặt một list mutable ở class có thể khiến các instance cùng sửa một danh sách.

```python
class Cart:
    def __init__(self):
        self.items = []

    def add(self, product):
        self.items.append(product)

first, second = Cart(), Cart()
first.add("book")
assert first.items == ["book"]
assert second.items == []
```

Mục tiêu là nhận diện nơi lưu trạng thái và giải thích vai trò self. Tiêu chí hoàn thành là tạo hai giỏ hàng độc lập và viết kiểm tra phát hiện trường hợp items vô tình được khai báo ở class.

[Python 3.13 — Classes](https://docs.python.org/3.13/tutorial/classes.html)
