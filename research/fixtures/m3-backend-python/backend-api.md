# API Python — hợp đồng request body

Tài liệu thử nghiệm M3 cho Backend Python/Fresher. Nội dung tự biên soạn, cần review trước phát hành học tập.

Trong FastAPI, model Pydantic mô tả request body và các trường dữ liệu. Framework phân tích, kiểm tra dữ liệu và đưa cấu trúc đó vào tài liệu OpenAPI. Kiểm tra kiểu dữ liệu cần được kết hợp với quyền truy cập và các quy tắc nghiệp vụ phía server.

```python
from pydantic import BaseModel, Field

class ProductInput(BaseModel):
    name: str = Field(min_length=1)
    price: float = Field(gt=0)
```

Mục tiêu là xây dựng hợp đồng đầu vào rõ ràng. Tiêu chí hoàn thành là giải thích trường bắt buộc, kiểu dữ liệu và ràng buộc giá dương, rồi kiểm tra request thiếu name hoặc price không hợp lệ. Ví dụ là fixture học tập và chưa đại diện một API triển khai đầy đủ.

[FastAPI — Request Body](https://fastapi.tiangolo.com/tutorial/body/)
