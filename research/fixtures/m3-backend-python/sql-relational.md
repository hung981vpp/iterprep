# SQL — join và nhóm dữ liệu

Tài liệu thử nghiệm M3 cho Backend Python/Fresher. Nội dung tự biên soạn, cần review trước phát hành học tập.

INNER JOIN giữ các tổ hợp hàng thỏa điều kiện nối. LEFT JOIN còn giữ hàng bên trái không có hàng tương ứng, với các cột bên phải là NULL. WHERE lọc hàng trước khi nhóm; HAVING lọc kết quả của các nhóm.

```sql
SELECT u.id, COUNT(o.id) AS order_count
FROM users AS u
LEFT JOIN orders AS o ON o.user_id = u.id
GROUP BY u.id
HAVING COUNT(o.id) >= 2;
```

COUNT(o.id) đếm giá trị khác NULL. Mục tiêu là giải thích từng giai đoạn của truy vấn. Tiêu chí hoàn thành là dựng dữ liệu nhỏ có người chưa đặt hàng, dự đoán kết quả và nêu vì sao chuyển điều kiện từ ON sang WHERE có thể loại hàng không khớp.

[PostgreSQL 17 — The SQL Language](https://www.postgresql.org/docs/17/tutorial-sql.html)
