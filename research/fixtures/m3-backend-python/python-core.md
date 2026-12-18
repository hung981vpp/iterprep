# Python — đối tượng và collection

Tài liệu thử nghiệm M3 cho Backend Python/Fresher. Nội dung tự biên soạn, cần review trước phát hành học tập.

Một tên biến tham chiếu tới đối tượng. Khi hai tên cùng tham chiếu một list, sửa list qua một tên cũng làm thay đổi dữ liệu quan sát qua tên còn lại. List là mutable; tuple giữ cố định tập tham chiếu phần tử sau khi tạo. Tuple vẫn có thể chứa đối tượng mutable.

```python
left = [1, 2]
right = left
right.append(3)
copy = left.copy()
copy.append(4)
assert left == [1, 2, 3]
assert copy == [1, 2, 3, 4]
```

Mục tiêu học là giải thích alias và shallow copy bằng ví dụ. Tiêu chí hoàn thành là dự đoán đúng hai list, rồi giải thích vì sao phần tử nested mutable vẫn có thể được chia sẻ sau shallow copy.

Nguồn đối chiếu ở cuối tài liệu. Bản ghi này chỉ dùng để thử retrieval và citation.

[Python 3.13 — Data Structures](https://docs.python.org/3.13/tutorial/datastructures.html)
