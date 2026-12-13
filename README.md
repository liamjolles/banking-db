Banking Database Application
Eli Fassler, Liam Jolles

Our Phase 3 project. The database is in MySQL and the app is written in Python using Streamlit for the interface. The app does the three functions from Phase 2:

1. Open an account
2. Transfer money between accounts
3. View an account's balance and last 20 transactions


Files

- schema.sql - creates the database and tables
- data.sql - fills the tables with sample data
- app.py - the app
- requirements.txt - Python packages needed


Setup

1. MySQL

Install MySQL Server and make sure it's running. Then open MySQL Workbench, connect to your local server, and run schema.sql and then data.sql.

2. Python packages

In a terminal, inside the project folder:

    python3 -m venv .venv
    source .venv/bin/activate
    pip install -r requirements.txt

3. Password

Open app.py and change the password on this line to your MySQL root password:

    DB = dict(host="127.0.0.1", user="root", password="BankDemo123!", database="bank")

4. Run it

    streamlit run app.py

It opens in the browser at http://localhost:8501.

Examples:

- View customer 1, account 1001 to see a balance and recent transactions
- Transfer $100 from 1001 to 1002 as customer 1
- Try transferring $99999 to see the overdraft check fail
- Try transferring into account 1018 to see the frozen account check

To reset the data, just run schema.sql and data.sql again.
