"""
初始化示範資料：建立一個教師帳號、一個學生帳號，以及一題 UVA10922 "The 9's"。

用法（在 project_webai 資料夾、venv 已啟動的情況下）：
    python seed.py

重複執行是安全的：已存在的帳號/題目不會重複建立。
"""

from main import SessionLocal, User, Problem, Class, get_password_hash

TEACHER = {"username": "teacher", "password": "teacher123", "real_name": "示範教師", "identity": 0}
STUDENT = {"username": "student", "password": "student123", "real_name": "示範學生", "identity": 1,
           "student_id": 11111131, "student_grade": 4}

PROBLEM = {
    "title": "The 9's",
    "description": (
        "給定一個整數，判斷它是不是 9 的倍數；若是，再輸出它的 9-degree"
        "（反覆做數字和直到剩一位數所需的次數）。輸入以 0 結束。\n\n"
        "輸入格式：每行一個整數，最後一行為 0 表示結束。\n"
        "輸出格式：\n"
        "  n is not a multiple of 9.\n"
        "  n is a multiple of 9 and has 9-degree d."
    ),
    "hint": "輸出的答案符合結果就好，不要求程式行數",
    "test_input": "150\n999999\n756\n38941\n0\n",
    "answer_output": (
        "150 is not a multiple of 9.\n"
        "999999 is a multiple of 9 and has 9-degree 2.\n"
        "756 is a multiple of 9 and has 9-degree 2.\n"
        "38941 is not a multiple of 9.\n"
    ),
    "sample_solution": (
        "def nine(n):\n"
        "    ct = 0\n"
        "    while n >= 10:\n"
        "        n = sum(int(c) for c in str(n))\n"
        "        ct += 1\n"
        "    return ct if n == 9 else 0\n"
        "\n"
        "while True:\n"
        "    n = int(input())\n"
        "    if n == 0:\n"
        "        break\n"
        "    d = nine(n)\n"
        "    if d == 0:\n"
        '        print(n, "is not a multiple of 9.")\n'
        "    else:\n"
        '        print(n, "is a multiple of 9 and has 9-degree %d." % d)\n'
    ),
}


def main():
    db = SessionLocal()
    try:
        cls = db.query(Class).filter(Class.name == "計算機概論").first()
        if not cls:
            cls = Class(name="計算機概論")
            db.add(cls)
            db.flush()
            print("建立班級：計算機概論")

        for spec in (TEACHER, STUDENT):
            if db.query(User).filter(User.username == spec["username"]).first():
                print(f"帳號 {spec['username']} 已存在，略過")
                continue
            u = User(
                username=spec["username"],
                hashed_password=get_password_hash(spec["password"]),
                real_name=spec["real_name"],
                identity=spec["identity"],
                class_id=cls.id,
                class_name=cls.name,
                student_id=spec.get("student_id"),
                student_grade=spec.get("student_grade"),
            )
            db.add(u)
            print(f"建立帳號 {spec['username']} / {spec['password']}")

        if not db.query(Problem).filter(Problem.title == PROBLEM["title"]).first():
            db.add(Problem(**PROBLEM))
            print(f"建立題目：{PROBLEM['title']}")
        else:
            print(f"題目 {PROBLEM['title']} 已存在，略過")

        db.commit()
        print("\n完成。可用以下帳號登入：")
        print("  教師 teacher / teacher123")
        print("  學生 student / student123")
    finally:
        db.close()


if __name__ == "__main__":
    main()
