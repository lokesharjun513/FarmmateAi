import os
from dotenv import load_dotenv
import smtplib
from email.message import EmailMessage
import sys
import argparse

# Load .env
load_dotenv()

def send_test_email(recipient):
    host = os.getenv("SMTP_HOST")
    port = os.getenv("SMTP_PORT")
    username = os.getenv("SMTP_USER")
    password = os.getenv("SMTP_PASS")
    from_address = os.getenv("SMTP_FROM")

    if not all([host, port, username, password, from_address]):
        print("Error: Missing SMTP environment variables.")
        sys.exit(1)

    msg = EmailMessage()
    msg["From"] = from_address
    msg["To"] = recipient
    msg["Subject"] = "FarmMate AI — SMTP Test"
    msg.set_content("This is a test email from FarmMate AI.\n\nIf you received this message, SMTP email delivery is working.\n\nNo password reset was requested.")

    try:
        print("Connecting to SMTP server...")
        server = smtplib.SMTP(host, int(port), timeout=15)
        server.ehlo()
        print("Starting TLS...")
        server.starttls()
        server.ehlo()
        print("Authenticating...")
        server.login(username, password)
        print("Sending email...")
        server.send_message(msg)
        server.quit()
        print("Success: Email sent.")
    except Exception as e:
        print(f"SMTP failed: {type(e).__name__}")
        sys.exit(1)

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--to", required=True, help="Recipient email address")
    args = parser.parse_args()
    send_test_email(args.to)
