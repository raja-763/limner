using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using System.Windows.Forms.Automation;
using EazyDesc.Core;

namespace EazyDesc.App;

/// <summary>
/// A window worked entirely from the keyboard. Every shortcut uses Control or Escape.
/// NVDA and JAWS commands use Insert or Caps Lock, so they do not take these.
/// </summary>
internal sealed class KeyboardForm : Form
{
    public Dictionary<Keys, Action> Shortcuts { get; } = new();

    public Label Status { get; } = new() { AutoSize = true, Dock = DockStyle.Top, Padding = new Padding(0, 0, 0, 8) };

    public KeyboardForm(string title, string help, params Control[] body)
    {
        Text = title;
        Font = SystemFonts.MessageBoxFont ?? Font;
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(620, 440);
        MinimumSize = new Size(440, 320);
        StartPosition = FormStartPosition.CenterScreen;
        Padding = new Padding(12);
        ShowInTaskbar = true;

        var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1 };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        layout.Controls.Add(Status);
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        foreach (var control in body)
        {
            var stretches = control is TextBox { Multiline: true, ReadOnly: true };
            layout.RowStyles.Add(stretches ? new RowStyle(SizeType.Percent, 100) : new RowStyle(SizeType.AutoSize));
            control.Dock = DockStyle.Fill;
            layout.Controls.Add(control);
        }
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.Controls.Add(new Label
        {
            Text = help, AutoSize = true, MaximumSize = new Size(580, 0), Padding = new Padding(0, 8, 0, 0),
        });
        Controls.Add(layout);
    }

    public bool Press(Keys keys)
    {
        if (!Shortcuts.TryGetValue(keys, out var run)) return false;
        run();
        return true;
    }

    protected override bool ProcessCmdKey(ref Message message, Keys keys) =>
        Press(keys) || base.ProcessCmdKey(ref message, keys);

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        // Closing only hides, so the last description can be shown again.
        if (e.CloseReason == CloseReason.UserClosing)
        {
            e.Cancel = true;
            Hide();
            Dismissed?.Invoke();
        }
        base.OnFormClosing(e);
    }

    /// <summary>The user closed this window.</summary>
    public event Action? Dismissed;
}

/// <summary>The description window and the follow-up window.</summary>
internal sealed class EazyDescWindows : IDisposable
{
    public const string DescriptionHelp =
        "Control R asks a follow-up. Control Shift C copies the description. " +
        "Control T tries again. Control K sets the API key. Control Comma opens Preferences. Escape closes.";
    public const string FollowUpHelp =
        "Enter sends your question. Control D goes back to the description. " +
        "Control Shift C copies the answers. Escape closes this window.";

    private readonly Session _session;
    private IntPtr _cameFrom;

    public KeyboardForm DescriptionForm { get; }
    public KeyboardForm FollowUpForm { get; }
    public TextBox DescriptionText { get; } = ReadingBox("Description");
    public TextBox Answers { get; } = ReadingBox("Questions and answers");
    public TextBox Question { get; } = new() { AccessibleName = "Follow-up question", PlaceholderText = "Ask a follow-up question" };

    /// <summary>Asks the app to set the API key.</summary>
    public Action SetKey { get; set; } = () => { };

    public Action OpenPreferences { get; set; } = () => { };

    /// <summary>Puts text on the clipboard.</summary>
    public Action<string> Copy { get; set; } = text => Clipboard.SetText(text);

    public EazyDescWindows(Session session)
    {
        _session = session;
        DescriptionForm = new KeyboardForm("EazyDesc Description", DescriptionHelp, DescriptionText);
        FollowUpForm = new KeyboardForm("EazyDesc Follow-up", FollowUpHelp, Answers, Question);

        var description = DescriptionForm.Shortcuts;
        description[Keys.Control | Keys.R] = ShowFollowUp;
        description[Keys.Control | Keys.Shift | Keys.C] = CopyDescription;
        description[Keys.Control | Keys.T] = _session.TryAgain;
        description[Keys.Control | Keys.K] = () => SetKey();
        description[Keys.Control | Keys.Oemcomma] = () => OpenPreferences();
        description[Keys.Control | Keys.W] = DescriptionForm.Close;
        description[Keys.Escape] = DescriptionForm.Close;

        var followUp = FollowUpForm.Shortcuts;
        followUp[Keys.Enter] = SendQuestion;
        followUp[Keys.Control | Keys.Enter] = SendQuestion;
        followUp[Keys.Control | Keys.D] = ShowDescription;
        followUp[Keys.Control | Keys.Shift | Keys.C] = CopyAnswers;
        followUp[Keys.Control | Keys.K] = () => SetKey();
        followUp[Keys.Control | Keys.Oemcomma] = () => OpenPreferences();
        followUp[Keys.Control | Keys.W] = FollowUpForm.Close;
        followUp[Keys.Escape] = FollowUpForm.Close;

        DescriptionForm.Dismissed += () => { FollowUpForm.Hide(); Finish(); };
        FollowUpForm.Dismissed += () =>
        {
            if (DescriptionForm.Visible) ShowDescription();
            else Finish();
        };
        _session.Changed += Refresh;
    }

    private static TextBox ReadingBox(string name) => new()
    {
        Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical, AccessibleName = name,
        BackColor = SystemColors.Window,
    };

    /// <summary>The screen reader says this without moving, like a live region on a web page.</summary>
    public void Announce(string message) => Announce(message,
        FollowUpForm.Visible && Form.ActiveForm == FollowUpForm ? FollowUpForm : DescriptionForm);

    public void Announce(string message, KeyboardForm source)
    {
        if (!source.Status.IsHandleCreated) return;
        source.Status.AccessibilityObject.RaiseAutomationNotification(AutomationNotificationKind.ActionCompleted,
            AutomationNotificationProcessing.ImportantMostRecent, message);
    }

    public void Describe(FocusedItem item)
    {
        FollowUpForm.Hide();
        Question.Clear();
        ShowDescription();
        _session.Describe(item.Picture.Data, item.Picture.MediaType, item.SpokenText);
    }

    public void Fail(string message)
    {
        FollowUpForm.Hide();
        ShowDescription();
        _session.Fail(message);
    }

    public void ShowDescription() => Bring(DescriptionForm, DescriptionText);

    public void ShowFollowUp()
    {
        if (_session.HasDescription) Bring(FollowUpForm, Question);
        else _session.Report("There is no description to ask about yet.");
    }

    private void Bring(Form form, Control focus)
    {
        var front = Native.GetForegroundWindow();
        if (front != IntPtr.Zero && !Ours(front)) _cameFrom = front;
        form.Show();
        if (form.WindowState == FormWindowState.Minimized) form.WindowState = FormWindowState.Normal;
        form.Activate();
        Native.SetForegroundWindow(form.Handle);
        focus.Focus();
    }

    private bool Ours(IntPtr window) =>
        new[] { DescriptionForm, FollowUpForm }.Any(form => form.IsHandleCreated && form.Handle == window);

    public void SendQuestion()
    {
        if (_session.Ask(Question.Text)) Question.Clear();
    }

    private void CopyDescription()
    {
        if (!_session.HasDescription) { _session.Report("Nothing to copy yet."); return; }
        Copy(Lines(_session.Description));
        _session.Report("Description copied.");
    }

    private void CopyAnswers()
    {
        if (Answers.TextLength == 0) { _session.Report("Nothing to copy yet."); return; }
        Copy(Answers.Text);
        _session.Report("Answers copied.");
    }

    private static string Lines(string text) => text.Replace("\r\n", "\n").Replace("\n", "\r\n");

    private void Refresh()
    {
        DescriptionForm.Status.Text = _session.Status;
        FollowUpForm.Status.Text = _session.Status;
        // Until there is a description, the box holds the status, so it is read on arrival.
        Show(DescriptionText, Lines(_session.HasDescription ? _session.Description : _session.Status));
        Show(Answers, Lines(string.Join("\n\n",
            _session.FollowUps.Select(item => $"You asked: {item.Question}\n{item.Answer}"))));
        if (Question.TextLength == 0 && _session.Unanswered is { } unanswered) Question.Text = unanswered;
    }

    /// <summary>Leaves the box alone when nothing changed, so the reader keeps its place.</summary>
    private static void Show(TextBox box, string text)
    {
        if (box.Text != text) box.Text = text;
    }

    /// <summary>Stops waiting and gives the keyboard back to the app the user came from.</summary>
    private void Finish()
    {
        _session.Stop();
        if (_cameFrom != IntPtr.Zero && Native.IsWindow(_cameFrom)) Native.SetForegroundWindow(_cameFrom);
    }

    public void Dispose()
    {
        DescriptionForm.Dispose();
        FollowUpForm.Dispose();
    }
}
